class_name StationTalents
extends RefCounted
## 監管輔助特質（瞬閃 Blink／虛空傳送 Teleport）＋ 破陣者內在天賦系統（對標《第五人格》官方數值，去版權命名）
## ------------------------------------------------------------
## 監管輔助特質（開局二選一，按鍵 V）：
##   - "blink"（瞬閃／閃現）：開場冷卻 60s / 冷卻 120s，朝面向瞬移最多 1.75 格，僅供穿越高牆／矮牆／窗／已倒封鎖板
##     （防穿模保底：嚴禁落入實牆／巨石／未啟用地下室封門／邊界外；找不到合法落點不耗 CD）
##   - "teleport"（虛空傳送）：開場冷卻 50s / 冷卻 100s，1.6s 雙端預警前搖，傳送至封印石／傳送陣／拘束尖刺旁合法空地
##     （防卡死保底：施放期間被震暈自動中斷；落點即時重驗 can_stand_state；絕不傳入未啟用地下室）
## 破陣者天賦（四大終極天賦任選 2＋七項數值小天賦，全原創去版權命名）：
##   - "last_spark"（餘燼復燃／復燃，3點）：最後一座封印石解封瞬間，受傷→健康／倒地→受傷（+1.0 血）＋ 5s 50% 加速
##   - "oath_guard"（不屈誓約／誓約，6點）：救下拘束隊友後雙方獲得 20s 延遲結算護盾（期間吃傷不倒地、結束統一結算、禁治療，每局 1 次）
##   - "wind_vault"（疾影跨越／疾跨，9點）：跨越窗戶或已倒板獲得 3s 加速（心跳內 +50%、外 +25%，窗／板獨立 40s CD）
##   - "phase_step"（瞬步殘影／殘影，12點，按鍵 C）：主動衝刺 1.0 格（~3.6m），期間 0.40s 免傷免控（開場 CD 50s / CD 120s）
##   小天賦（真實數值加成）：
##   - "self_rise"（絕處逢生）：每局 1 次倒地自癒上限突破，直接起立為受傷
##   - "slow_chair"（假寐 3 層）：拘束倒數減緩 9%（60s → ~65.9s）
##   - "quick_heal"（癒合＋醫者）：受治療與治療隊友速度 +20%
##   - "heavy_slam"（巨力 3 層）：放倒封鎖板砸暈監管時長 +20%（3.5s → 4.2s）
##   - "soft_step"（雲中漫步 3 層）：移動留下的足跡殘留時間 -2.0s（5.0s → 3.0s）
##   - "iron_will"（不屈不撓 3 層）：倒地爬行速度 +60%、倒地自癒速度 +20%
##   - "beacon_link"（受難）：被拘束時所有隊友共享視野資訊

const HUNTER_TRAITS := {
	"blink": {
		"id": "blink", "name": "瞬閃", "alias": "閃現",
		"init_cd": 60.0, "cd": 120.0, "range": 1.75,
		"desc": "開場 60s / CD 120s｜朝面向瞬移 1.75 格，專供穿越高垣／矮垣／窗／已倒板（非遠距位移，嚴格合法落點校正）"
	},
	"teleport": {
		"id": "teleport", "name": "虛空傳送", "alias": "傳送",
		"init_cd": 50.0, "cd": 100.0, "cast_time": 1.6,
		"desc": "開場 50s / CD 100s｜1.6s 雙端預警前搖，傳送至視野內封印石／傳送陣／有人封印尖刺旁合法空地"
	}
}

const HUNTER_TRAIT_ORDER := ["blink", "teleport"]

const MAJOR_TALENTS := {
	"last_spark": {"id": "last_spark", "name": "餘燼復燃", "alias": "復燃", "branch": 3, "desc": "第5座封印石解封瞬間回復1.0血並+50%速5s"},
	"oath_guard": {"id": "oath_guard", "name": "不屈誓約", "alias": "誓約", "branch": 6, "desc": "救下隊友後雙方獲得20s延遲結算護盾(每局1次)"},
	"wind_vault": {"id": "wind_vault", "name": "疾影跨越", "alias": "疾跨", "branch": 9, "desc": "翻窗/翻板後+50%速3s(窗板獨立40sCD，心跳外半速)"},
	"phase_step": {"id": "phase_step", "name": "瞬步殘影", "alias": "殘影", "branch": 12, "desc": "按C主動衝刺3.6m，0.4s免傷免控(開場50s/CD120s)"}
}

const TALENT_PRESETS := {
	"36": {"id": "36", "label": "36 復燃＋誓約", "majors": ["last_spark", "oath_guard"], "minors": ["self_rise", "slow_chair", "quick_heal", "beacon_link"]},
	"39": {"id": "39", "label": "39 復燃＋疾跨", "majors": ["last_spark", "wind_vault"], "minors": ["self_rise", "quick_heal", "heavy_slam", "soft_step"]},
	"129": {"id": "129", "label": "129 殘影＋疾跨", "majors": ["phase_step", "wind_vault"], "minors": ["self_rise", "heavy_slam", "soft_step", "iron_will"]},
	"123": {"id": "123", "label": "123 殘影＋復燃", "majors": ["phase_step", "last_spark"], "minors": ["self_rise", "quick_heal", "iron_will", "beacon_link"]}
}

const TALENT_PRESET_ORDER := ["36", "39", "129", "123"]

static func default_preset_for_role(char_id: String) -> String:
	match char_id:
		"revenant", "rockwall_guardian":
			return "36"
		"knight":
			return "123"
		"gale_feather":
			return "129"
		_:
			return "39"

static func trait_info(trait_id: String) -> Dictionary:
	return HUNTER_TRAITS.get(trait_id, HUNTER_TRAITS["blink"])

static func has_major(p: Dictionary, tid: String) -> bool:
	var arr: Variant = p.get("talents_major", [])
	return arr is Array and (tid in arr)

static func has_minor(p: Dictionary, tid: String) -> bool:
	var arr: Variant = p.get("talents_minor", [])
	return arr is Array and (tid in arr)

static func init_hunter_trait(state: Dictionary, reg: Dictionary, opts: Dictionary) -> void:
	state["teleports"] = []
	state["blink_fx"] = []
	var tid: String = str(opts.get("hunter_trait", "blink"))
	if not HUNTER_TRAITS.has(tid):
		tid = "blink"
	var info: Dictionary = trait_info(tid)
	reg["trait_id"] = tid
	reg["trait_name"] = str(info["name"])
	reg["trait_cd"] = float(info["init_cd"])
	reg["trait_max_cd"] = float(info["cd"])
	reg["trait_target_id"] = ""
	reg["final_verdict_t"] = 0.0

static func init_survivor_talents(s: Dictionary, preset_id: String, custom_majors: Variant = null, custom_minors: Variant = null) -> void:
	var pid: String = preset_id if TALENT_PRESETS.has(preset_id) else default_preset_for_role(str(s.get("char_id", "base_runner")))
	var pre: Dictionary = TALENT_PRESETS[pid]
	var majors: Array = (custom_majors as Array).duplicate() if (custom_majors is Array and (custom_majors as Array).size() > 0) else (pre["majors"] as Array).duplicate()
	var minors: Array = (custom_minors as Array).duplicate() if (custom_minors is Array) else (pre["minors"] as Array).duplicate()
	s["talent_preset"] = pid
	s["talents_major"] = majors
	s["talents_minor"] = minors
	# 終極天賦狀態
	s["oath_guard_used"] = false
	s["oath_guard_t"] = 0.0
	s["oath_pending_dmg"] = 0.0
	s["vault_win_cd"] = 0.0
	s["vault_pal_cd"] = 0.0
	s["talent_boost_t"] = 0.0
	s["talent_boost_mul"] = 1.0
	s["phase_cd"] = 50.0 if ("phase_step" in majors) else 0.0
	s["phase_dash_t"] = 0.0
	s["phase_dash_dx"] = 1.0
	s["phase_dash_dy"] = 0.0
	# 小天賦狀態
	s["self_rise_used"] = false
	s["self_rise_prog"] = 0.0
	if "quick_heal" in minors:
		s["heal_received_mul"] = float(s.get("heal_received_mul", 1.0)) * 1.20

static func is_in_sealed_basement(state: Dictionary, x: float, y: float) -> bool:
	var tx: int = int(floor(x))
	var ty: int = int(floor(y))
	var ab: String = str(state.get("active_basement", "nw"))
	if ab != "nw" and StationRules.is_basement_nw(tx, ty):
		return true
	if ab != "se" and StationRules.is_basement_se(tx, ty):
		return true
	return false

# 瞬閃（閃現）合法落點搜尋：支援穿過高垣／矮垣／窗／已倒板，嚴禁穿出界或進未啟用地下室
static func find_blink_landing(state: Dictionary, ox: float, oy: float, ang: float, max_dist: float, r: float) -> Variant:
	var dx: float = cos(ang)
	var dy: float = sin(ang)
	var clamp_lo_x := 1.2
	var clamp_hi_x := float(StationRules.W) - 1.2
	var clamp_lo_y := 1.2
	var clamp_hi_y := float(StationRules.H) - 1.2

	# 1) 優先嘗試理想距離（1.75 格）及略微延伸（僅在理想落點恰好嵌在牆／板／窗內時向外多探 0.20～0.40 格，避免被頂回原地）
	var ideal_x: float = clampf(ox + dx * max_dist, clamp_lo_x, clamp_hi_x)
	var ideal_y: float = clampf(oy + dy * max_dist, clamp_lo_y, clamp_hi_y)
	if not is_in_sealed_basement(state, ideal_x, ideal_y) and StationRules.can_stand_state(state, ideal_x, ideal_y, r):
		return Vector2(ideal_x, ideal_y)
	for ext in [0.20, 0.40]:
		var ex: float = clampf(ox + dx * (max_dist + ext), clamp_lo_x, clamp_hi_x)
		var ey: float = clampf(oy + dy * (max_dist + ext), clamp_lo_y, clamp_hi_y)
		if not is_in_sealed_basement(state, ex, ey) and StationRules.can_stand_state(state, ex, ey, r):
			return Vector2(ex, ey)

	# 2) 理想落點被巨石／裝置擋住時，沿射線往回逐步搜尋最近合法站位（至少位移 0.6 格）
	var d_cur: float = max_dist - 0.25
	while d_cur >= 0.6:
		var bx: float = clampf(ox + dx * d_cur, clamp_lo_x, clamp_hi_x)
		var by: float = clampf(oy + dy * d_cur, clamp_lo_y, clamp_hi_y)
		if not is_in_sealed_basement(state, bx, by) and StationRules.can_stand_state(state, bx, by, r):
			return Vector2(bx, by)
		d_cur -= 0.25

	# 3) 最後檢查側向微偏移（避免卡在柱子或窄角死縫）
	var px: float = -dy
	var py: float = dx
	for side_off in [0.45, -0.45]:
		var sx: float = clampf(ideal_x + px * side_off, clamp_lo_x, clamp_hi_x)
		var sy: float = clampf(ideal_y + py * side_off, clamp_lo_y, clamp_hi_y)
		if not is_in_sealed_basement(state, sx, sy) and StationRules.can_stand_state(state, sx, sy, r):
			return Vector2(sx, sy)
	return null

# 列出所有合法傳送目標（未完成封印石／傳送陣／有人封印尖刺）
static func list_teleport_targets(state: Dictionary) -> Array:
	var out: Array = []
	for m in state["machines"]:
		if not bool(m["done"]):
			out.append({"kind": "machine", "id": str(m["id"]), "label": str(m.get("label", m["id"])), "x": float(m["x"]), "y": float(m["y"]), "active": int(m.get("workers", 0)) > 0})
	for g in state["gates"]:
		out.append({"kind": "gate", "id": str(g["id"]), "label": str(g.get("label", g["id"])), "x": float(g["x"]), "y": float(g["y"]), "active": bool(state.get("gates_powered", false))})
	for c in state["chairs"]:
		if c["occupant"] != null:
			out.append({"kind": "chair", "id": str(c["id"]), "label": "拘束尖刺", "x": float(c["x"]), "y": float(c["y"]), "active": true})
	return out

static func find_teleport_landing(state: Dictionary, tx: float, ty: float, r: float) -> Variant:
	var dirs := [
		Vector2(0, 1), Vector2(0, -1), Vector2(1, 0), Vector2(-1, 0),
		Vector2(0.707, 0.707), Vector2(-0.707, 0.707), Vector2(0.707, -0.707), Vector2(-0.707, -0.707)
	]
	for rad in [1.25, 1.60, 1.95]:
		for dv in dirs:
			var lx: float = clampf(tx + dv.x * rad, 1.2, float(StationRules.W) - 1.2)
			var ly: float = clampf(ty + dv.y * rad, 1.2, float(StationRules.H) - 1.2)
			if not is_in_sealed_basement(state, lx, ly) and StationRules.can_stand_state(state, lx, ly, r):
				return Vector2(lx, ly)
	return null

# 檢查目標（封印石／傳送陣／尖刺）是否位於監管者當前視角錐內（預設半角 ±52° ≈ 104° 視角）
static func in_hunter_view(reg: Dictionary, tx: float, ty: float, half_fov: float = 0.92) -> bool:
	var rx: float = float(reg["x"])
	var ry: float = float(reg["y"])
	var dx: float = tx - rx
	var dy: float = ty - ry
	if dx * dx + dy * dy < 0.01:
		return true
	var ang: float = atan2(dy, dx)
	var diff: float = absf(wrapf(ang - float(reg.get("facing", 0.0)), -PI, PI))
	return diff <= half_fov

static func _pick_best_teleport_target(state: Dictionary, reg: Dictionary, explicit_id: String = "", require_view: bool = true) -> Dictionary:
	var tgts := list_teleport_targets(state)
	if tgts.is_empty():
		return {}
	if explicit_id != "":
		for t in tgts:
			if str(t["id"]) == explicit_id:
				if require_view and not in_hunter_view(reg, float(t["x"]), float(t["y"])):
					return {}
				return t
		return {}
	var rx: float = float(reg["x"])
	var ry: float = float(reg["y"])
	var best: Dictionary = {}
	var best_sc := -9999.0
	for t in tgts:
		var d: float = StationRules._dist(rx, ry, float(t["x"]), float(t["y"]))
		if d < 5.0:
			continue
		if require_view and not in_hunter_view(reg, float(t["x"]), float(t["y"])):
			continue
		var sc: float = d * 0.1
		if str(t["kind"]) == "gate" and bool(state.get("gates_powered", false)):
			sc += 25.0
		elif str(t["kind"]) == "machine" and bool(t.get("active", false)):
			sc += 18.0
		elif str(t["kind"]) == "chair":
			sc += 12.0
		if sc > best_sc:
			best_sc = sc
			best = t
	return best

static func try_use_hunter_trait(state: Dictionary, reg: Dictionary, inp: Dictionary) -> bool:
	if not bool(inp.get("trait", false)):
		return false
	if float(reg.get("trait_cd", 0.0)) > 0.0:
		return false
	if reg["carrying_id"] != null or reg["action"] != null or float(reg["recovery"]) > 0.0 or float(reg.get("stun_t", 0.0)) > 0.0 or float(reg.get("silence_t", 0.0)) > 0.0:
		return false
	var tid: String = str(reg.get("trait_id", "blink"))
	var r: float = float(state["config"]["radius"])
	if tid == "blink":
		var ang: float = float(inp.get("aim", reg["facing"])) if inp.get("aim", null) != null else float(reg["facing"])
		var ox: float = float(reg["x"])
		var oy: float = float(reg["y"])
		var max_d: float = float(HUNTER_TRAITS["blink"]["range"])
		var dest = find_blink_landing(state, ox, oy, ang, max_d, r)
		if dest == null:
			return false
		var dv: Vector2 = dest
		reg["x"] = dv.x
		reg["y"] = dv.y
		reg["facing"] = ang
		reg["trait_cd"] = float(HUNTER_TRAITS["blink"]["cd"])
		reg["trait_max_cd"] = float(HUNTER_TRAITS["blink"]["cd"])
		var bfx: Array = state.get("blink_fx", [])
		bfx.append({"ox": ox, "oy": oy, "dx": dv.x, "dy": dv.y, "t_left": 0.55, "t_max": 0.55})
		state["blink_fx"] = bfx
		StationRules.add_event(state, "trait_blink", "%s 發動【瞬閃】！" % str(reg["name"]), {"fx_x": ox, "fx_y": oy, "x": dv.x, "y": dv.y})
		return true
	elif tid == "teleport":
		var explicit_id: String = str(inp.get("trait_target_id", ""))
		var req_view: bool = bool(inp.get("require_view", explicit_id == ""))
		var tgt := _pick_best_teleport_target(state, reg, explicit_id, req_view)
		if tgt.is_empty():
			return false
		var land = find_teleport_landing(state, float(tgt["x"]), float(tgt["y"]), r)
		if land == null:
			return false
		var lv: Vector2 = land
		var cast_t: float = float(HUNTER_TRAITS["teleport"]["cast_time"])
		reg["action"] = {
			"type": "cast_teleport",
			"target_id": str(tgt["id"]),
			"dest": lv,
			"progress": 0.0,
			"duration": cast_t
		}
		state["teleports"] = [{
			"ox": float(reg["x"]), "oy": float(reg["y"]),
			"dx": lv.x, "dy": lv.y,
			"t_left": cast_t, "t_max": cast_t,
			"label": str(tgt.get("label", tgt["id"]))
		}]
		StationRules.add_event(state, "trait_teleport_cast", "%s 正在引導【虛空傳送】→ %s…" % [str(reg["name"]), str(tgt.get("label", tgt["id"]))], {"fx_x": reg["x"], "fx_y": reg["y"], "x": lv.x, "y": lv.y})
		return true
	return false

static func finish_teleport(state: Dictionary, reg: Dictionary, act: Dictionary) -> void:
	var ox: float = float(reg["x"])
	var oy: float = float(reg["y"])
	var dest: Vector2 = act["dest"]
	var r: float = float(state["config"]["radius"])
	if is_in_sealed_basement(state, dest.x, dest.y) or not StationRules.can_stand_state(state, dest.x, dest.y, r):
		var safe = find_teleport_landing(state, dest.x, dest.y, r)
		if safe != null:
			dest = safe
		else:
			dest = Vector2(ox, oy)
	reg["x"] = dest.x
	reg["y"] = dest.y
	reg["trait_cd"] = float(HUNTER_TRAITS["teleport"]["cd"])
	reg["trait_max_cd"] = float(HUNTER_TRAITS["teleport"]["cd"])
	state["teleports"].clear()
	StationRules.add_event(state, "trait_teleport_done", "%s 完成【虛空傳送】降臨 %s！" % [str(reg["name"]), str(act.get("target_id", ""))], {"fx_x": ox, "fx_y": oy, "x": dest.x, "y": dest.y})

static func cancel_teleport_if_active(state: Dictionary, reg: Dictionary) -> void:
	var act = reg.get("action", null)
	if act is Dictionary and str(act.get("type", "")) == "cast_teleport":
		reg["action"] = null
		reg["trait_cd"] = maxf(float(reg.get("trait_cd", 0.0)), 15.0)
		state["teleports"].clear()
		StationRules.add_event(state, "trait_teleport_cancel", "%s 的【虛空傳送】被打斷！（15s 冷卻）" % str(reg["name"]), {"x": reg["x"], "y": reg["y"]})

# 餘燼復燃（原大心臟）＋ 裁決者終末裁決（原一刀斬）：第 5 座封印石解封瞬間觸發
static func trigger_last_spark_all(state: Dictionary) -> void:
	var reg_fv := StationRules.regulator_of(state)
	if not reg_fv.is_empty():
		reg_fv["final_verdict_t"] = 120.0
		StationRules.add_event(state, "talent_final_verdict", "【終末裁決】5 座封印石已解封！%s 獲得 120s 終局一擊（普攻 2.0 傷）！" % str(reg_fv["name"]), {"x": reg_fv["x"], "y": reg_fv["y"]})
	for s in StationRules.survivor_list(state):
		if not has_major(s, "last_spark"):
			continue
		var st_s: String = str(s["state"])
		if st_s == "healthy" or st_s == "injured" or st_s == "downed":
			if float(s.get("oath_guard_t", 0.0)) > 0.0:
				# 搏命期間取消延遲傷害並回復 1 血
				s["oath_pending_dmg"] = 0.0
				s["oath_guard_t"] = 0.0
			if st_s == "downed":
				s["state"] = "injured"
				s["hp"] = 1.0
				s["burrowed"] = false
				s["burrow_t"] = 0.0
			elif st_s == "injured":
				s["state"] = "healthy"
				s["hp"] = 2.0
			s["talent_boost_t"] = 5.0
			s["talent_boost_mul"] = 1.50
			s["invuln"] = maxf(float(s.get("invuln", 0.0)), 0.8)
			StationRules.add_event(state, "talent_last_spark", "【餘燼復燃】%s 瞬間回復並獲得 5s 疾速！" % str(s["name"]), {"who": s["id"], "x": s["x"], "y": s["y"]})

# 化險為夷（搏命）：救人成功時觸發，雙方進入 20s 延遲結算狀態
static func trigger_oath_guard(state: Dictionary, rescuer: Dictionary, rescued: Dictionary) -> void:
	if not has_major(rescuer, "oath_guard") or bool(rescuer.get("oath_guard_used", false)):
		return
	rescuer["oath_guard_used"] = true
	rescuer["oath_guard_t"] = 20.0
	rescuer["oath_pending_dmg"] = 0.0
	rescued["oath_guard_t"] = 20.0
	rescued["oath_pending_dmg"] = 0.0
	StationRules.add_event(state, "talent_oath_guard", "【不屈誓約】%s 與 %s 進入 20s 死線護盾！" % [str(rescuer["name"]), str(rescued["name"])], {"who": rescued["id"], "x": rescued["x"], "y": rescued["y"]})

# 膝跳反射（雙彈）：翻窗／翻板完成時觸發
static func trigger_wind_vault(state: Dictionary, p: Dictionary, is_window: bool) -> void:
	if not has_major(p, "wind_vault"):
		return
	var cd_key := "vault_win_cd" if is_window else "vault_pal_cd"
	if float(p.get(cd_key, 0.0)) > 0.0:
		return
	p[cd_key] = 40.0
	var reg := StationRules.regulator_of(state)
	var d_reg := StationRules._dist(float(p["x"]), float(p["y"]), float(reg["x"]), float(reg["y"]))
	var in_hb: bool = d_reg <= float(state["config"].get("heartbeat_range", 11.0))
	var mul: float = 1.50 if in_hb else 1.25
	p["talent_boost_t"] = maxf(float(p.get("talent_boost_t", 0.0)), 3.0)
	p["talent_boost_mul"] = maxf(float(p.get("talent_boost_mul", 1.0)), mul)
	StationRules.add_event(state, "talent_wind_vault", "【疾影跨越】%s 跨越加速 +%.0f%% (3s)！" % [str(p["name"]), (mul - 1.0) * 100.0], {"who": p["id"], "x": p["x"], "y": p["y"]})

# 飛輪效應：主動按鍵 C 觸發短距離 0.40s 免傷免控衝刺
static func try_use_phase_step(state: Dictionary, p: Dictionary, inp: Dictionary) -> bool:
	if not bool(inp.get("talent", false)):
		return false
	if not has_major(p, "phase_step") or float(p.get("phase_cd", 0.0)) > 0.0:
		return false
	var st_p: String = str(p["state"])
	if (st_p != "healthy" and st_p != "injured") or bool(p.get("on_bastion", false)):
		return false
	var mx: float = float(inp.get("move_x", 0.0))
	var my: float = float(inp.get("move_y", 0.0))
	var ang: float = atan2(my, mx) if (mx * mx + my * my) > 0.04 else float(p.get("facing", 0.0))
	p["phase_dash_dx"] = cos(ang)
	p["phase_dash_dy"] = sin(ang)
	p["phase_dash_t"] = 0.40
	p["phase_cd"] = 120.0
	p["invuln"] = maxf(float(p.get("invuln", 0.0)), 0.42)
	p["action"] = null
	StationRules.add_event(state, "talent_phase_step", "【瞬步殘影】%s 極限瞬步閃避！" % str(p["name"]), {"who": p["id"], "x": p["x"], "y": p["y"]})
	return true

static func step_phase_dash(state: Dictionary, p: Dictionary, dt: float) -> void:
	var t: float = float(p.get("phase_dash_t", 0.0))
	if t <= 0.0:
		return
	var r: float = float(state["config"]["radius"])
	var spd: float = 1.0 / 0.40 # 0.40s 衝刺 1.0 格（~3.6m）
	var vx: float = float(p.get("phase_dash_dx", 1.0)) * spd * dt
	var vy: float = float(p.get("phase_dash_dy", 0.0)) * spd * dt
	var nx: float = float(p["x"]) + vx
	var ny: float = float(p["y"]) + vy
	if StationRules.can_stand_state(state, nx, ny, r):
		p["x"] = nx
		p["y"] = ny
	elif StationRules.can_stand_state(state, nx, float(p["y"]), r):
		p["x"] = nx
	elif StationRules.can_stand_state(state, float(p["x"]), ny, r):
		p["y"] = ny
	p["phase_dash_t"] = maxf(0.0, t - dt)

# 每拍更新特質冷卻、傳送預警、天賦 CD、搏命延遲結算與絕處逢生
static func step_all(state: Dictionary, dt: float) -> void:
	var reg := StationRules.regulator_of(state)
	reg["trait_cd"] = maxf(0.0, float(reg.get("trait_cd", 0.0)) - dt)
	reg["final_verdict_t"] = maxf(0.0, float(reg.get("final_verdict_t", 0.0)) - dt)
	var tps: Array = state.get("teleports", [])
	for ti in range(tps.size() - 1, -1, -1):
		tps[ti]["t_left"] = maxf(0.0, float(tps[ti]["t_left"]) - dt)
		if float(tps[ti]["t_left"]) <= 0.0:
			tps.remove_at(ti)
	var bfx_s: Array = state.get("blink_fx", [])
	for bi in range(bfx_s.size() - 1, -1, -1):
		bfx_s[bi]["t_left"] = maxf(0.0, float(bfx_s[bi]["t_left"]) - dt)
		if float(bfx_s[bi]["t_left"]) <= 0.0:
			bfx_s.remove_at(bi)

	for s in StationRules.survivor_list(state):
		s["vault_win_cd"] = maxf(0.0, float(s.get("vault_win_cd", 0.0)) - dt)
		s["vault_pal_cd"] = maxf(0.0, float(s.get("vault_pal_cd", 0.0)) - dt)
		s["phase_cd"] = maxf(0.0, float(s.get("phase_cd", 0.0)) - dt)
		if float(s.get("talent_boost_t", 0.0)) > 0.0:
			s["talent_boost_t"] = maxf(0.0, float(s.get("talent_boost_t", 0.0)) - dt)
			if float(s.get("talent_boost_t", 0.0)) <= 0.0:
				s["talent_boost_mul"] = 1.0
		# 化險為夷（搏命）20s 到期統一結算累積傷害
		if float(s.get("oath_guard_t", 0.0)) > 0.0:
			s["oath_guard_t"] = maxf(0.0, float(s.get("oath_guard_t", 0.0)) - dt)
			if float(s.get("oath_guard_t", 0.0)) <= 0.0:
				var pd: float = float(s.get("oath_pending_dmg", 0.0))
				s["oath_pending_dmg"] = 0.0
				if pd > 0.01 and (s["state"] == "healthy" or s["state"] == "injured"):
					var nhp: float = maxf(0.0, roundf((float(s.get("hp", 1.0)) - pd) * 2.0) * 0.5)
					s["hp"] = nhp
					if nhp <= 0.001:
						s["hp"] = 0.0
						s["state"] = "downed"
						s["action"] = null
						s["on_bastion"] = false
						state["stats"]["downs"] += 1
						StationRules.add_event(state, "oath_settle", "【不屈誓約】結束！%s 結算延遲傷害倒地！" % str(s["name"]), {"who": s["id"], "x": s["x"], "y": s["y"]})
					else:
						s["state"] = "injured"
		# 絕處逢生（非活屍角色倒地可自起立 1 次，20s；不屈不撓 +20% 速）
		if str(s.get("char_id", "")) != "revenant" and str(s["state"]) == "downed" and has_minor(s, "self_rise") and not bool(s.get("self_rise_used", false)):
			var sr_mul: float = 1.20 if has_minor(s, "iron_will") else 1.0
			s["self_rise_prog"] = float(s.get("self_rise_prog", 0.0)) + dt * sr_mul
			if float(s["self_rise_prog"]) >= 20.0:
				s["self_rise_used"] = true
				s["self_rise_prog"] = 0.0
				s["state"] = "injured"
				s["hp"] = 1.0
				s["invuln"] = 1.2
				StationRules.add_event(state, "talent_self_rise", "【絕處逢生】%s 自癒起立！" % str(s["name"]), {"who": s["id"], "x": s["x"], "y": s["y"]})
		elif str(s["state"]) != "downed":
			s["self_rise_prog"] = 0.0
