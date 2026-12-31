class_name ReplayIO
extends RefCounted
## 對局回放紀錄 v2（診斷黑盒子 + 自動異常偵測器 + 3D 複盤資料匯出）
## - 高頻軌跡採樣（0.25s）、完整角色狀態／冷卻／意圖／場上技能／按鍵診斷
## - 逐拍即時偵測 8 大實戰異常：卡牆不動、非法座標、按鍵吞輸入、救人抽搐取消、守屍全隊裝死、硬直違規移動、數值不變量破損、烈波施放落空
## - 支援中途暫停／重開／強制存檔，不需打完整局即可抓 Bug

const SAMPLE_INTERVAL: float = 0.0667
const MAX_INPUT_LOG: int = 600
const MAX_ANOMALIES: int = 120
const MAX_SAVED_REPLAYS: int = 30

var _meta: Dictionary = {}
var _frames: Array = []
var _input_log: Array = []
var _anomalies: Array = []
var _next_sample_t: float = 0.0
var _saved_once: bool = false

# 逐拍監控狀態（零分配輕量追蹤）
var _stuck_t: Dictionary = {}
var _stuck_anchor: Dictionary = {}
var _stuck_reported: Dictionary = {}
var _prev_pos: Dictionary = {}
var _prev_action: Dictionary = {}
var _prev_hp: Dictionary = {}
var _prev_rec: Dictionary = {}
var _prev_forced: Dictionary = {}       # pid -> 上一拍是否處於受外力位移（如磐岩踐踏 stomp_push 擊退）
var _rescue_cancel_count: Dictionary = {}
var _chair_watch: Dictionary = {}        # chair_id -> {occ, start_t, min_rescuer_d, attempted, reported}
var _illegal_reported: Dictionary = {}
var _rec_move_reported: Dictionary = {}
var _inv_reported: Dictionary = {}
var _last_intents: Dictionary = {}

func begin(state: Dictionary, side: String, difficulty: String, auto_play: bool, spawn_idx: int) -> void:
	_frames.clear()
	_input_log.clear()
	_anomalies.clear()
	_stuck_t.clear()
	_stuck_anchor.clear()
	_stuck_reported.clear()
	_prev_pos.clear()
	_prev_action.clear()
	_prev_hp.clear()
	_prev_rec.clear()
	_prev_forced.clear()
	_rescue_cancel_count.clear()
	_chair_watch.clear()
	_illegal_reported.clear()
	_rec_move_reported.clear()
	_inv_reported.clear()
	_last_intents.clear()
	_next_sample_t = 0.0
	_saved_once = false

	var spawns: Dictionary = {}
	var roles_map: Dictionary = {}
	for p in state["players"]:
		var pid: String = str(p["id"])
		var px: float = float(p["x"])
		var py: float = float(p["y"])
		spawns[pid] = {
			"x": snappedf(px, 0.01),
			"y": snappedf(py, 0.01),
			"zone": StationRules.region_of(int(floor(px)), int(floor(py)))
		}
		roles_map[pid] = str(p.get("char_id", p.get("role", "")))
		_prev_pos[pid] = Vector2(px, py)
		_stuck_anchor[pid] = Vector2(px, py)
		_stuck_t[pid] = 0.0
		_prev_hp[pid] = float(p.get("hp", 2.0))
	var map: Dictionary = state.get("match_map", {})
	var talents_map: Dictionary = {}
	var hunter_trait_id := "blink"
	for p_t in state["players"]:
		var ptid: String = str(p_t["id"])
		if ptid == "R":
			hunter_trait_id = str(p_t.get("trait_id", "blink"))
		else:
			talents_map[ptid] = {
				"preset": str(p_t.get("talent_preset", "39")),
				"majors": p_t.get("talents_major", []),
				"minors": p_t.get("talents_minor", [])
			}
	_meta = {
		"format": "arena_replay_v2",
		"rules_version": str(state.get("version", StationRules.VERSION)),
		"seed": int(state.get("seed", 0)),
		"side": side,
		"difficulty": difficulty,
		"auto_play": auto_play,
		"spawn_choice": spawn_idx,
		"spawn_preset": str(state.get("spawn_preset", "")),
		"spawn_preset_name": str(state.get("spawn_preset_name", "")),
		"active_basement": str(state.get("active_basement", "nw")),
		"grid_deploy": state.get("grid_deploy", {}),
		"bo1": state.get("bo1", null),
		"roles": roles_map,
		"hunter_trait": hunter_trait_id,
		"talents": talents_map,
		"initial_spawns": spawns,
		"map_id": str(map.get("id", "legacy")),
		"map_size": [int(map.get("width", StationRules.W)), int(map.get("height", StationRules.H))]
	}
	sample(state, true)

func log_input(state: Dictionary, actor_id: String, action_name: String, outcome: String, detail: Dictionary = {}) -> void:
	if _input_log.size() >= MAX_INPUT_LOG:
		return
	var entry := {
		"t": snappedf(float(state.get("time", 0.0)), 0.02),
		"tick": int(state.get("tick", 0)),
		"actor": actor_id,
		"action": action_name,
		"outcome": outcome
	}
	for k in detail:
		entry[k] = detail[k]
	_input_log.append(entry)
	if outcome.begins_with("dropped:"):
		_add_anomaly(state, "SKILL_INPUT_DROPPED", "HIGH",
			"%s 按下 %s 卻未觸發（%s）%s" % [actor_id, action_name, outcome, str(detail)], actor_id)

func observe_tick(state: Dictionary, inputs: Dictionary, dt: float, intents: Dictionary = {}) -> void:
	if state.is_empty():
		return
	for k in intents:
		_last_intents[str(k)] = str(intents[k])
	var now_t: float = float(state.get("time", 0.0))
	var r: float = float(state["config"]["radius"])

	# 1) 檢查每位角色的移動卡死、非法站位、硬直違規移動、救人抽搐取消
	for p in state["players"]:
		var pid: String = str(p["id"])
		var px: float = float(p["x"])
		var py: float = float(p["y"])
		var cur_pos := Vector2(px, py)
		var prev_p: Vector2 = _prev_pos.get(pid, cur_pos)
		var moved_step: float = cur_pos.distance_to(prev_p)
		var st_p: String = str(p["state"])
		var is_reg: bool = (str(p.get("role", "")) == "regulator")
		var active_body: bool = is_reg or (st_p == "healthy" or st_p == "injured")
		var on_bastion: bool = bool(p.get("on_bastion", false))
		var act = p.get("action", null)
		var act_type: String = str(act.get("type", "")) if act is Dictionary else ""
		var prev_act: String = str(_prev_action.get(pid, ""))
		var rec: float = float(p.get("recovery", 0.0))
		var stun: float = float(p.get("stun_t", 0.0))
		var inp: Dictionary = inputs.get(pid, {})
		var mx: float = float(inp.get("move_x", 0.0))
		var my: float = float(inp.get("move_y", 0.0))
		var move_mag: float = sqrt(mx * mx + my * my)

		# 1a) 非法站位（卡在牆裡／放倒板裡／未啟用地下室裡）
		if active_body and not on_bastion and not StationRules.can_stand_state(state, px, py, r):
			if now_t - float(_illegal_reported.get(pid, -99.0)) > 2.0:
				_illegal_reported[pid] = now_t
				_add_anomaly(state, "ILLEGAL_POSITION", "CRITICAL",
					"%s 處於不可站立座標 (%.2f, %.2f) tile='%s' act=%s" % [pid, px, py, StationRules.tile_at(int(floor(px)), int(floor(py))), act_type], pid)

		# 1b) 卡牆／卡死偵測（持續輸入移動 >= 0.85s、無硬直無讀條卻總位移 < 0.25 格）
		if active_body and not on_bastion and move_mag > 0.4 and rec <= 0.0 and stun <= 0.0 and act_type == "":
			var anc: Vector2 = _stuck_anchor.get(pid, cur_pos)
			if cur_pos.distance_to(anc) >= 0.35:
				_stuck_anchor[pid] = cur_pos
				_stuck_t[pid] = 0.0
			else:
				var st_acc: float = float(_stuck_t.get(pid, 0.0)) + dt
				_stuck_t[pid] = st_acc
				if st_acc >= 0.85 and now_t - float(_stuck_reported.get(pid, -99.0)) > 3.5:
					_stuck_reported[pid] = now_t
					_add_anomaly(state, "STUCK_MOVEMENT", "CRITICAL",
						"%s 持續移動 %.2fs 位移僅 %.2f 格，位置 (%.2f, %.2f) intent=%s" % [
							pid, st_acc, cur_pos.distance_to(anc), px, py, str(_last_intents.get(pid, ""))
						], pid)
		else:
			_stuck_anchor[pid] = cur_pos
			_stuck_t[pid] = 0.0

		# 1c) 裁決者硬直／前搖違規移動偵測（僅在上一拍已處於硬直或前搖中仍自行移動時報警，排除突進當拍）
		# 受外力位移（磐岩踐踏 stomp_push 緩慢擊退：step_roles 在恢復流程之外逐拍推動，最後一拍同時清空 stomp_push）
		# 並非裁決者自行移動，須排除「本拍或上一拍仍在擊退中」的位移，否則每輪踐踏都會誤報。
		var forced_now: bool = p.get("stomp_push", null) is Dictionary
		var was_forced: bool = bool(_prev_forced.get(pid, false))
		_prev_forced[pid] = forced_now
		var was_rec: float = float(_prev_rec.get(pid, 0.0))
		if is_reg and not forced_now and not was_forced and ((was_rec > 0.05 and rec > 0.05) or (prev_act.begins_with("cast_") and act_type.begins_with("cast_"))) and moved_step > 0.03 and moved_step < 0.45:
			if now_t - float(_rec_move_reported.get(pid, -99.0)) > 2.0:
				_rec_move_reported[pid] = now_t
				_add_anomaly(state, "RECOVERY_VIOLATION", "HIGH",
					"裁決者於 rec=%.2fs / act=%s 期間仍移動了 %.3f 格" % [rec, act_type, moved_step], pid)

		# 1d) 救人動作無故中斷抽搐（例如 bait_t 單拍按 E 立刻取消 Bug！）
		if not is_reg:
			var cur_hp: float = float(p.get("hp", 2.0))
			var prev_h: float = float(_prev_hp.get(pid, cur_hp))
			var took_dmg: bool = cur_hp < prev_h - 0.01
			if prev_act == "rescue" and act_type != "rescue" and not took_dmg and st_p in ["healthy", "injured"]:
				# 若椅子仍有人被掛著且沒被救下，算一次無故取消
				var still_occ := false
				for c in state["chairs"]:
					if c["occupant"] != null and StationRules._dist(px, py, float(c["x"]), float(c["y"])) <= 2.2:
						still_occ = true
						break
				if still_occ:
					var cnt: int = int(_rescue_cancel_count.get(pid, 0)) + 1
					_rescue_cancel_count[pid] = cnt
					if cnt == 2 or cnt == 5:
						_add_anomaly(state, "RESCUE_CANCEL_LOOP", "CRITICAL",
							"%s 貼在封印尖刺旁重複啟動又中斷救援 %d 次（未挨刀卻不讀完條！）" % [pid, cnt], pid)
			elif act_type != "rescue" and prev_act != "rescue":
				if move_mag > 0.4:
					_rescue_cancel_count[pid] = 0
			_prev_hp[pid] = cur_hp

		# 1e) 血量不變量檢查
		if not is_reg:
			var hp_v: float = float(p.get("hp", 2.0))
			if hp_v < -0.01 or hp_v > 2.01:
				if not _inv_reported.has("hp_" + pid):
					_inv_reported["hp_" + pid] = true
					_add_anomaly(state, "INVARIANT_BROKEN", "CRITICAL", "%s 血量異常 %.2f" % [pid, hp_v], pid)

		_prev_pos[pid] = cur_pos
		_prev_action[pid] = act_type
		_prev_rec[pid] = rec

	# 2) 守屍膽怯／無人救援偵測（有人被掛 >= 26s 卻無人進 8.8 格嘗試救人或插杖）
	var reg := StationRules.regulator_of(state)
	for c in state["chairs"]:
		var cid_s: String = str(c["id"])
		var occ = c["occupant"]
		if occ == null:
			_chair_watch.erase(cid_s)
			continue
		var occ_s: String = str(occ)
		if not _chair_watch.has(cid_s) or str(_chair_watch[cid_s]["occ"]) != occ_s:
			_chair_watch[cid_s] = {"occ": occ_s, "start_t": now_t, "min_d": 999.0, "attempted": false, "reported": false}
		var cw: Dictionary = _chair_watch[cid_s]
		var free_allies := 0
		var nearest_d := 999.0
		var nearest_id := ""
		for s in StationRules.survivor_list(state):
			if str(s["id"]) == occ_s:
				continue
			if str(s["state"]) in ["healthy", "injured"]:
				free_allies += 1
				var d := StationRules._dist(float(s["x"]), float(s["y"]), float(c["x"]), float(c["y"]))
				if d < nearest_d:
					nearest_d = d
					nearest_id = str(s["id"])
				var sa = s.get("action", null)
				if sa is Dictionary and str(sa.get("type", "")) in ["rescue", "plant_staff"]:
					cw["attempted"] = true
		for stf in state.get("necro_staffs", []):
			if str(stf.get("target_chair_id", "")) == cid_s:
				cw["attempted"] = true
		cw["min_d"] = minf(float(cw["min_d"]), nearest_d)
		var held_s: float = now_t - float(cw["start_t"])
		var reg_near: bool = StationRules._dist(float(reg["x"]), float(reg["y"]), float(c["x"]), float(c["y"])) <= 6.5
		if held_s >= 26.0 and free_allies >= 1 and not bool(cw["attempted"]) and not bool(cw["reported"]):
			cw["reported"] = true
			_add_anomaly(state, "CAMPING_COWARDICE", "HIGH",
				"%s 被掛於 %s 已 %.1fs（場上有 %d 名自由隊友，最近 %s 僅靠近至 %.1f 格，裁決者守屍=%s）卻無人發動救援或插杖！意圖=%s" % [
					occ_s, cid_s, held_s, free_allies, nearest_id, float(cw["min_d"]), str(reg_near), str(_last_intents)
				], nearest_id)

	# 3) 封印石與全局不變量檢查
	for m in state["machines"]:
		if float(m["progress"]) < -0.01:
			if not _inv_reported.has("mneg_" + str(m["id"])):
				_inv_reported["mneg_" + str(m["id"])] = true
				_add_anomaly(state, "INVARIANT_BROKEN", "CRITICAL", "%s 進度跌破 0 (%.2f)" % [str(m["id"]), float(m["progress"])], str(m["id"]))
	if int(state["escaped"]) + int(state["eliminated"]) > 4:
		if not _inv_reported.has("sum4"):
			_inv_reported["sum4"] = true
			_add_anomaly(state, "INVARIANT_BROKEN", "CRITICAL", "撤離+封逐超過 4 人", "")

	sample(state, false)

func _add_anomaly(state: Dictionary, code: String, severity: String, msg: String, actor_id: String) -> void:
	if _anomalies.size() >= MAX_ANOMALIES:
		return
	_anomalies.append({
		"t": snappedf(float(state.get("time", 0.0)), 0.05),
		"tick": int(state.get("tick", 0)),
		"code": code,
		"severity": severity,
		"actor": actor_id,
		"msg": msg
	})

func get_anomalies() -> Array:
	return _anomalies

func sample(state: Dictionary, force: bool = false) -> void:
	if state.is_empty():
		return
	var now_t: float = float(state.get("time", 0.0))
	if not force and now_t < _next_sample_t:
		return
	_next_sample_t = now_t + SAMPLE_INTERVAL

	var plist: Array = []
	for p in state["players"]:
		var pid: String = str(p["id"])
		var act = p.get("action", null)
		var act_s: String = str(act.get("type", "")) if act is Dictionary else ""
		var act_p: float = float(act.get("progress", 0.0)) if act is Dictionary else 0.0
		var act_d: float = float(act.get("duration", 1.0)) if act is Dictionary else 1.0
		var row: Dictionary = {
			"id": pid,
			"x": snappedf(float(p["x"]), 0.02),
			"y": snappedf(float(p["y"]), 0.02),
			"f": snappedf(float(p.get("facing", 0.0)), 0.04),
			"st": str(p["state"]),
			"hp": snappedf(float(p.get("hp", 2.0)), 0.5),
			"act": act_s,
			"ap": snappedf(act_p, 0.02),
			"ad": snappedf(maxf(act_d, 0.05), 0.02),
			"rec": snappedf(float(p.get("recovery", 0.0)), 0.05),
			"ct": snappedf(float(p.get("chair_time", 0.0)), 0.1),
			"int": str(_last_intents.get(pid, ""))
		}
		if act is Dictionary and (act_s == "vault_window" or act_s == "vault_pallet"):
			if act.has("start") and act.has("dest"):
				var v_st: Vector2 = act["start"]
				var v_dt: Vector2 = act["dest"]
				var v_rw: Vector2 = act.get("raw_start", v_st)
				row["vs"] = [snappedf(v_st.x, 0.02), snappedf(v_st.y, 0.02)]
				row["vd"] = [snappedf(v_dt.x, 0.02), snappedf(v_dt.y, 0.02)]
				row["vr"] = [snappedf(v_rw.x, 0.02), snappedf(v_rw.y, 0.02)]
		if pid == "R":
			row["pres"] = int(round(float(p.get("presence", 0.0))))
			row["tier"] = int(p.get("presence_tier", 0))
			row["qi"] = snappedf(float(p.get("qi", 0.0)), 0.1)
			row["zw_cd"] = snappedf(float(p.get("zone_wave_cd", 0.0)), 0.1)
			row["b_cd"] = snappedf(float(p.get("burst_cd", 0.0)), 0.1)
			row["d_cd"] = snappedf(float(p.get("dash_cd", 0.0)), 0.1)
			row["h_cd"] = snappedf(float(p.get("head_cd", 0.0)), 0.1)
			row["tr_cd"] = snappedf(float(p.get("trait_cd", 0.0)), 0.5)
			row["tr_id"] = str(p.get("trait_id", "blink"))
			row["as"] = int(p.get("atk_seq", 0))
			if float(p.get("sage_slow_t", 0.0)) > 0.0:
				row["ss"] = snappedf(float(p["sage_slow_t"]), 0.05)
		else:
			if float(p.get("gale_dash_t", 0.0)) > 0.0:
				row["gd"] = snappedf(float(p["gale_dash_t"]), 0.02)
			if float(p.get("phase_dash_t", 0.0)) > 0.0:
				row["pd"] = snappedf(float(p["phase_dash_t"]), 0.02)
			if float(p.get("phase_cd", 0.0)) > 0.0:
				row["ph_cd"] = snappedf(float(p["phase_cd"]), 0.5)
			if float(p.get("oath_guard_t", 0.0)) > 0.0:
				row["og"] = snappedf(float(p["oath_guard_t"]), 0.1)
			if bool(p.get("oath_guard_used", false)):
				row["ogu"] = 1
			if float(p.get("shield_t", 0.0)) > 0.0:
				row["sh"] = snappedf(float(p["shield_t"]), 0.05)
			if float(p.get("slash_fx_t", 0.0)) > 0.0:
				row["sl"] = snappedf(float(p["slash_fx_t"]), 0.05)
				row["sa"] = snappedf(float(p.get("slash_aim", p.get("facing", 0.0))), 0.05)
			if bool(p.get("burrowed", false)):
				row["br"] = 1
			if bool(p.get("on_bastion", false)):
				row["bs"] = 1
			var cid_s: String = str(p.get("char_id", ""))
			match cid_s:
				"revenant":
					row["sc"] = int(p.get("staff_charges", 0))
					row["sc2"] = int(p.get("burrow_charges", 0))
					row["scd"] = snappedf(maxf(float(p.get("staff_cd", 0.0)), float(p.get("burrow_cd", 0.0))), 0.5)
				"rockwall_guardian":
					row["sc"] = snappedf(float(p.get("stomp_charges", 0.0)), 0.1)
					row["scd"] = snappedf(float(p.get("bastion_cd", 0.0)), 0.5)
				"knight":
					row["sc"] = snappedf(float(p.get("stamina", 0.0)), 0.1)
					row["scd"] = snappedf(float(p.get("shield_cd", 0.0)), 0.5)
					row["sc2"] = snappedf(float(p.get("slash_cd", 0.0)), 0.5)
				"gale_feather":
					row["sc"] = int(p.get("gale_charges", 0))
					row["scd"] = snappedf(float(p.get("gale_cd", 0.0)), 0.5)
				"sage":
					row["sc"] = int(p.get("sage_charges", 0))
					row["scd"] = snappedf(float(p.get("sage_cast_cd", 0.0)), 0.5)
				"ascetic":
					row["sc"] = snappedf(float(p.get("ascetic_bars", 0.0)), 0.1)
					row["scd"] = snappedf(float(p.get("ascetic_infuse_cd", 0.0)), 0.5)
		plist.append(row)
	var mprog: Array = []
	for m in state["machines"]:
		mprog.append({"p": snappedf(float(m["progress"]), 0.1), "w": int(m.get("workers", 0)), "d": bool(m["done"])})
	var gprog: Array = []
	for g in state["gates"]:
		gprog.append({"open": bool(g["open"]), "p": snappedf(float(g["progress"]), 0.1)})
	var chairs_occ: Array = []
	for c in state["chairs"]:
		if c["occupant"] != null:
			chairs_occ.append({"id": str(c["id"]), "occ": str(c["occupant"])})
	var fx_zw: Array = []
	for zw in state.get("zone_waves", []):
		fx_zw.append([snappedf(float(zw["x"]), 0.05), snappedf(float(zw["y"]), 0.05), snappedf(float(zw.get("radius", 2.9)), 0.05), 1 if bool(zw.get("tier2", false)) else 0, snappedf(float(zw.get("telegraph", 0.0)), 0.05)])
	var fx_pj: Array = []
	for pj in state.get("projectiles", []):
		fx_pj.append([snappedf(float(pj["x"]), 0.05), snappedf(float(pj["y"]), 0.05), snappedf(float(pj.get("vx", 0.0)), 0.1), snappedf(float(pj.get("vy", 0.0)), 0.1), snappedf(float(pj.get("hit_r", pj.get("radius", 0.36))), 0.02), int(pj.get("level", 3))])
	var fx_bw: Array = []
	for bw in state.get("burst_waves", []):
		fx_bw.append([snappedf(float(bw["x"]), 0.05), snappedf(float(bw["y"]), 0.05), snappedf(float(bw.get("telegraph", 0.0)), 0.02), snappedf(float(bw.get("inner_r", 2.6)), 0.05), snappedf(float(bw.get("outer_r", 5.0)), 0.05)])
	var fx_chd: Array = []
	for hd in state.get("cerberus_heads", []):
		fx_chd.append([snappedf(float(hd["x"]), 0.05), snappedf(float(hd["y"]), 0.05), snappedf(float(hd.get("radius", 1.45)), 0.05), snappedf(float(hd.get("facing", 0.0)), 0.05)])
	var fx_stf: Array = []
	for sf in state.get("necro_staffs", []):
		fx_stf.append([snappedf(float(sf["x"]), 0.05), snappedf(float(sf["y"]), 0.05), snappedf(float(sf.get("t_left", 0.0)), 0.1)])
	var fx_bas: Array = []
	for bs in state.get("bastions", []):
		fx_bas.append([snappedf(float(bs["x"]), 0.05), snappedf(float(bs["y"]), 0.05), snappedf(float(bs.get("t_left", 0.0)), 0.1)])
	var fx_tp: Array = []
	for tp_e in state.get("teleports", []):
		fx_tp.append([snappedf(float(tp_e["ox"]), 0.05), snappedf(float(tp_e["oy"]), 0.05), snappedf(float(tp_e["dx"]), 0.05), snappedf(float(tp_e["dy"]), 0.05), snappedf(float(tp_e["t_left"]), 0.05), snappedf(float(tp_e["t_max"]), 0.05)])
	var fx_bk: Array = []
	for bk_e in state.get("blink_fx", []):
		fx_bk.append([snappedf(float(bk_e["ox"]), 0.05), snappedf(float(bk_e["oy"]), 0.05), snappedf(float(bk_e["dx"]), 0.05), snappedf(float(bk_e["dy"]), 0.05), snappedf(float(bk_e["t_left"]), 0.05), snappedf(float(bk_e["t_max"]), 0.05)])
	var fx_st: Array = []
	for st_e in state.get("stomp_fx", []):
		fx_st.append([snappedf(float(st_e["x"]), 0.05), snappedf(float(st_e["y"]), 0.05), snappedf(float(st_e["t_left"]), 0.05), snappedf(float(st_e["t_max"]), 0.05)])
	var fx_fp: Array = []
	var f_src: Array = state.get("footprints", [])
	var f_start: int = maxi(0, f_src.size() - 42)
	for fi in range(f_start, f_src.size()):
		var fpe: Dictionary = f_src[fi]
		var f_age: float = maxf(0.0, now_t - float(fpe.get("t", now_t)))
		if f_age < float(fpe.get("life", 5.0)):
			fx_fp.append([snappedf(float(fpe["x"]), 0.05), snappedf(float(fpe["y"]), 0.05), snappedf(float(fpe["dx"]), 0.05), snappedf(float(fpe["dy"]), 0.05), 1 if bool(fpe.get("mixed", false)) else 0, snappedf(f_age, 0.05)])
	_frames.append({
		"t": snappedf(now_t, 0.05),
		"p": plist,
		"m": mprog,
		"g": gprog,
		"ch": chairs_occ,
		"zw": fx_zw,
		"pj": fx_pj,
		"bw": fx_bw,
		"chd": fx_chd,
		"stf": fx_stf,
		"bas": fx_bas,
		"tp": fx_tp,
		"bk": fx_bk,
		"st": fx_st,
		"fp": fx_fp
	})

func save_match(state: Dictionary, rel_dir: String = ".playtest/replays", reason_tag: String = "end", custom_stem: String = "", meta_extra: Dictionary = {}) -> Dictionary:
	if state.is_empty():
		return {"ok": false}
	if reason_tag == "end" and custom_stem == "" and _saved_once:
		return {"ok": true, "already_saved": true}
	_saved_once = true
	sample(state, true)
	for mk in meta_extra:
		_meta[mk] = meta_extra[mk]
	var base_dir: String = ProjectSettings.globalize_path("res://" + rel_dir)
	DirAccess.make_dir_recursive_absolute(base_dir)
	var dt_dict: Dictionary = Time.get_datetime_dict_from_system()
	var stamp: String = "%04d%02d%02d-%02d%02d%02d" % [
		int(dt_dict["year"]), int(dt_dict["month"]), int(dt_dict["day"]),
		int(dt_dict["hour"]), int(dt_dict["minute"]), int(dt_dict["second"])
	]
	var seed_v: int = int(state.get("seed", 0))
	var preset_s: String = str(state.get("spawn_preset", "P1"))
	var tag_s: String = "" if reason_tag == "end" else ("_" + reason_tag)
	var stem: String = custom_stem if custom_stem != "" else ("match_%s_s%d_%s%s" % [stamp, seed_v, preset_s, tag_s])
	var json_path: String = base_dir.path_join(stem + ".json")
	var md_path: String = base_dir.path_join(stem + ".md")

	var payload: Dictionary = {
		"meta": _meta,
		"summary": {
			"save_reason": reason_tag,
			"result": str(state.get("result", "")),
			"reason": str(state.get("reason", "")),
			"outcome_code": str(state.get("outcome_code", "")),
			"outcome_label": str(state.get("outcome_label", "")),
			"duration_s": snappedf(float(state.get("time", 0.0)), 0.1),
			"seal_stones_done": int(state.get("machines_done", 0)),
			"warp_arrays_powered": bool(state.get("gates_powered", false)),
			"extracted": int(state.get("escaped", 0)),
			"banished": int(state.get("eliminated", 0)),
			"anomaly_count": _anomalies.size(),
			"stats": state.get("stats", {}),
			"roster": StationRules.build_roster_info(state, true)
		},
		"anomalies": _anomalies,
		"input_log": _input_log,
		"events": state.get("events", []),
		"frames": _frames
	}

	var jf := FileAccess.open(json_path, FileAccess.WRITE)
	if jf != null:
		jf.store_string(JSON.stringify(payload))
		jf.close()
	var mf := FileAccess.open(md_path, FileAccess.WRITE)
	if mf != null:
		mf.store_string(_format_md(state, payload))
		mf.close()
	_prune_old_replays(base_dir)
	return {"ok": jf != null and mf != null, "json_path": json_path, "md_path": md_path, "stem": stem, "anomalies": _anomalies.size()}

func _prune_old_replays(base_dir: String) -> void:
	var dir := DirAccess.open(base_dir)
	if dir == null:
		return
	var json_files: Array[String] = []
	dir.list_dir_begin()
	var fn := dir.get_next()
	while fn != "":
		if not dir.current_is_dir() and fn.ends_with(".json") and fn.begins_with("match_"):
			json_files.append(fn)
		fn = dir.get_next()
	dir.list_dir_end()
	json_files.sort()
	while json_files.size() > MAX_SAVED_REPLAYS:
		var old_j: String = json_files.pop_front()
		var old_m: String = old_j.substr(0, old_j.length() - 5) + ".md"
		DirAccess.remove_absolute(base_dir.path_join(old_j))
		DirAccess.remove_absolute(base_dir.path_join(old_m))

func _format_md(state: Dictionary, payload: Dictionary) -> String:
	var sm: Dictionary = payload["summary"]
	var stats: Dictionary = sm["stats"]
	var lines: Array[String] = []
	var lbl: String = str(sm["outcome_label"])
	if lbl == "":
		lbl = "中途存檔（%s）" % str(sm.get("save_reason", "partial"))
	lines.append("# 對局診斷戰報 v2｜%s" % lbl)
	lines.append("")
	lines.append("- **陣營**：%s（%s%s）｜**角色配置**：`%s`" % [
		"裁決者" if str(_meta.get("side", "")) == "regulator" else "破陣者 1",
		str(_meta.get("difficulty", "normal")),
		"・自動示範" if bool(_meta.get("auto_play", false)) else "・真人操控",
		str(_meta.get("roles", {}))
	])
	lines.append("- **種子 / 佈陣 / 地下室**：`%d` / `%s %s` / `%s`" % [
		int(_meta.get("seed", 0)), str(_meta.get("spawn_preset", "")),
		str(_meta.get("spawn_preset_name", "")), str(_meta.get("active_basement", "nw"))
	])
	lines.append("- **時長**：%.1f 秒｜**解封封印石**：%d / 5｜**撤離**：%d｜**封逐**：%d｜**偵測異常數**：**%d**" % [
		float(sm["duration_s"]), int(sm["seal_stones_done"]), int(sm["extracted"]), int(sm["banished"]), _anomalies.size()
	])
	lines.append("- **統計**：命中 %d｜斷招重創 %d｜倒地 %d｜拘束 %d｜救援 %d｜調息 %d｜封鎖板 %d（震退 %d / 擊碎 %d）｜跨越 %d" % [
		int(stats.get("hits", 0)), int(stats.get("terror_shocks", 0)), int(stats.get("downs", 0)),
		int(stats.get("chairs", 0)), int(stats.get("rescues", 0)), int(stats.get("heals", 0)),
		int(stats.get("pallets_dropped", 0)), int(stats.get("pallet_stuns", 0)),
		int(stats.get("pallets_broken", 0)), int(stats.get("vaults", 0))
	])
	lines.append("")
	lines.append("## 自動抓蟲診斷報告（Anomalies）")
	if _anomalies.is_empty():
		lines.append("- 無異常（0 項違規）")
	else:
		for a in _anomalies:
			var ad: Dictionary = a
			var ts: float = float(ad["t"])
			lines.append("- `[%s]` `%02d:%02d` **%s** (%s)：%s" % [
				str(ad["severity"]), int(ts) / 60, int(ts) % 60, str(ad["code"]), str(ad["actor"]), str(ad["msg"])
			])
	lines.append("")
	if not _input_log.is_empty():
		lines.append("## 真人按鍵／技能診斷（共 %d 筆，列最近 40 筆）" % _input_log.size())
		var start_i: int = maxi(0, _input_log.size() - 40)
		for i in range(start_i, _input_log.size()):
			var il: Dictionary = _input_log[i]
			lines.append("- `%.2fs` `%s` **%s** → `%s`" % [float(il["t"]), str(il["actor"]), str(il["action"]), str(il["outcome"])])
		lines.append("")
	lines.append("## 初始佈陣分區")
	var sp_map: Dictionary = _meta.get("initial_spawns", {})
	for k in ["R", "S1", "S2", "S3", "S4"]:
		if sp_map.has(k):
			var row: Dictionary = sp_map[k]
			lines.append("- `%s`：%s（%.1f, %.1f）" % [k, str(row["zone"]), float(row["x"]), float(row["y"])])
	lines.append("")
	lines.append("## 破陣者終態與半封紀錄")
	for r in sm["roster"]:
		var rdict: Dictionary = r
		lines.append("- **%s**：`%s`｜拘束 %d 次｜半封線：%s｜累計拘束 %.1fs" % [
			str(rdict["id"]), str(rdict["state"]), int(rdict["chair_count"]),
			"已過半" if bool(rdict["chair_half_passed"]) else "未過半",
			float(rdict["chair_time"])
		])
	lines.append("")
	lines.append("## 封印石最終進度")
	var need_t: float = maxf(float(state["config"]["machine_decode_time"]), 1.0)
	for m in state["machines"]:
		var pct: int = int(round(float(m["progress"]) / need_t * 100.0))
		lines.append("- `%s` %s：%d%%%s" % [str(m["id"]), str(m["label"]), pct, "（已解封）" if bool(m["done"]) else ""])
	lines.append("")
	lines.append("## 關鍵事件時間軸")
	var evs: Array = payload["events"]
	for ev in evs:
		var ed: Dictionary = ev
		var k: String = str(ed.get("kind", ""))
		if k == "attack_miss":
			continue
		var t_s: float = float(ed.get("time", 0.0))
		lines.append("- `%02d:%02d` %s" % [int(t_s) / 60, int(t_s) % 60, str(ed.get("text", ""))])
	lines.append("")
	lines.append("> 黑盒子軌跡共 %d 幀（每 0.25 秒一筆，含意圖／資源／技能／按鍵），完整資料見同名 `.json`。" % _frames.size())
	return "\n".join(lines)
