extends SceneTree
## 隔離式動畫／反應／交互精細測試套件（停掉無關 Bot，逐拍檢驗 1v1 與單人細節）
## 執行：godot --headless --path work/station3d -s res://scripts/test_interactions.gd

const ReplayIO = preload("res://scripts/replay_io.gd")
const Talents = preload("res://scripts/talents.gd")
const STEP := 1.0 / 60.0

var passed := 0
var failed := 0

func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		passed += 1
		print("[INTERACT] PASS %s" % label)
	else:
		failed += 1
		printerr("[INTERACT] FAIL %s%s" % [label, (" | " + detail) if detail != "" else ""])

func _init() -> void:
	_test_paused_bots_api()
	_test_window_vault_curve_and_side_entry()
	_test_pallet_drop_stun_break_and_vault()
	_test_hit_boost_and_cerberus_lunge_recovery()
	_test_rockwall_stomp_radius_and_knockback()
	_test_pickup_chair_rescue_timing_curves()
	_test_blink_and_teleport_telegraph_and_cancel()
	_test_hay_bale_corner_navigation_no_stuck()
	_test_wave_warden_lv3_vs_lv5_and_replay_meta()
	_test_role_based_12grid_spawn_and_decode_accel()
	_test_survivor_rebalance_suite()
	_test_cerberus_aim_head_and_converge()
	_test_replay_audit_excludes_stomp_push_forced_move()
	_test_bots_timber_wall_unstuck_and_wave_machine_pick()
	_test_bots_low_wall_nav_and_flee_anchor()
	print("[INTERACT] pass=%d fail=%d" % [passed, failed])
	quit(0 if failed == 0 else 1)

func _idle_inputs() -> Dictionary:
	return {"R": {}, "S1": {}, "S2": {}, "S3": {}, "S4": {}}

func _test_paused_bots_api() -> void:
	var st := StationRules.create_match({"seed": 77, "basement": "nw", "hunter_role": "cerberus"})
	var ctrls := StationBots.create_controllers("hard", {"paused_ids": ["R", "S2", "S3", "S4"]})
	var r0 := Vector2(float(StationRules.get_player(st, "R")["x"]), float(StationRules.get_player(st, "R")["y"]))
	var s2_0 := Vector2(float(StationRules.get_player(st, "S2")["x"]), float(StationRules.get_player(st, "S2")["y"]))
	var s1_0 := Vector2(float(StationRules.get_player(st, "S1")["x"]), float(StationRules.get_player(st, "S1")["y"]))
	for _i in range(90):
		StationBots.step_match(st, ctrls, STEP)
	var r1 := Vector2(float(StationRules.get_player(st, "R")["x"]), float(StationRules.get_player(st, "R")["y"]))
	var s2_1 := Vector2(float(StationRules.get_player(st, "S2")["x"]), float(StationRules.get_player(st, "S2")["y"]))
	var s1_1 := Vector2(float(StationRules.get_player(st, "S1")["x"]), float(StationRules.get_player(st, "S1")["y"]))
	_check(
		r0.distance_to(r1) < 0.001 and s2_0.distance_to(s2_1) < 0.001 and s1_0.distance_to(s1_1) > 1.5,
		"選擇性停用 Bot（paused_ids）：R/S2/S3/S4 完全凍結，僅 S1 獨立行動",
		"dR=%.4f dS2=%.4f dS1=%.2f" % [r0.distance_to(r1), s2_0.distance_to(s2_1), s1_0.distance_to(s1_1)]
	)

func _test_window_vault_curve_and_side_entry() -> void:
	var st := StationRules.create_match({"seed": 88, "basement": "nw", "hunter_role": "wave_warden"})
	var s1: Dictionary = StationRules.get_player(st, "S1")
	var w: Dictionary = st["windows"][0]
	var wx := float(w["x"])
	var wy := float(w["y"])
	var orient := str(w.get("orient", "ew"))
	# 故意從窗戶「側邊斜角」接近，測試強制正對翻越＋無瞬移跳幀
	var start_x := wx + (0.72 if orient == "ns" else 0.18)
	var start_y := wy + (0.18 if orient == "ns" else 0.72)
	if not StationRules.can_stand_state(st, start_x, start_y, 0.22):
		start_x = wx + (-0.72 if orient == "ns" else 0.0)
		start_y = wy + (0.0 if orient == "ns" else -0.72)
	s1["x"] = start_x
	s1["y"] = start_y
	s1["facing"] = PI * 0.5
	var rep := ReplayIO.new()
	rep.begin(st, "survivor", "normal", false, 0)
	var inps := _idle_inputs()
	var dvw := Vector2(wx - start_x, wy - start_y).normalized()
	inps["S1"] = {"interact": true, "move_x": dvw.x, "move_y": dvw.y}
	StationRules.step(st, inps, STEP)
	var act = s1.get("action", null)
	_check(act is Dictionary and str(act.get("type", "")) == "vault_window", "側邊接近窗戶能觸發 vault_window", "act=%s start=(%.2f,%.2f) w=(%.2f,%.2f,%s)" % [str(act), start_x, start_y, wx, wy, orient])
	var max_mid_step := 0.0
	var prev_pos := Vector2(float(s1["x"]), float(s1["y"]))
	var prog_mono := true
	var prev_p := 0.0
	var saw_replay_vault := false
	var saw_vs_vd := false
	for _i in range(80):
		StationRules.step(st, _idle_inputs(), STEP)
		rep.observe_tick(st, _idle_inputs(), STEP, {})
		var cur_pos := Vector2(float(s1["x"]), float(s1["y"]))
		var a2 = s1.get("action", null)
		if a2 is Dictionary and str(a2.get("type", "")) == "vault_window":
			var dp := cur_pos.distance_to(prev_pos)
			if dp > max_mid_step:
				max_mid_step = dp
			var p2 := float(a2.get("progress", 0.0))
			if p2 + 0.0001 < prev_p:
				prog_mono = false
			prev_p = p2
			saw_replay_vault = true
			if a2.has("raw_start") and a2.has("start") and a2.has("dest"):
				saw_vs_vd = true
		elif saw_replay_vault:
			break
		prev_pos = cur_pos
	var end_d_from_win := Vector2(float(s1["x"]), float(s1["y"])).distance_to(Vector2(wx, wy))
	_check(
		prog_mono and saw_vs_vd and max_mid_step <= 0.15 and end_d_from_win >= 0.70 and end_d_from_win <= 1.60 and StationRules.can_stand_state(st, float(s1["x"]), float(s1["y"]), 0.22),
		"翻窗曲線平滑（進度單調遞增、含 raw_start/start/dest 供渲染插值、落地合法）",
		"mono=%s vs_vd=%s max_mid=%.3f end_d=%.2f" % [str(prog_mono), str(saw_vs_vd), max_mid_step, end_d_from_win]
	)

func _test_pallet_drop_stun_break_and_vault() -> void:
	var st := StationRules.create_match({"seed": 89, "basement": "nw", "hunter_role": "cerberus"})
	var reg: Dictionary = StationRules.get_player(st, "R")
	var s1: Dictionary = StationRules.get_player(st, "S1")
	var pal: Dictionary = st["pallets"][0]
	var px := float(pal["x"])
	var py := float(pal["y"])
	var orient := str(pal.get("orient", "ew"))
	var off_a := Vector2(0.75, 0.0) if orient == "ns" else Vector2(0.0, 0.75)
	if not StationRules.can_stand_state(st, px + off_a.x, py + off_a.y, 0.22):
		off_a = -off_a
	s1["x"] = px + off_a.x
	s1["y"] = py + off_a.y
	reg["x"] = px
	reg["y"] = py
	var inps := _idle_inputs()
	inps["S1"] = {"interact": true}
	StationRules.step(st, inps, STEP)
	_check(
		str(pal["state"]) == "dropped" and float(reg["stun_t"]) >= 3.0,
		"放板砸暈裁決者並推離防卡板內（stun>=3.0s）",
		"pal=%s stun=%.2f reg=(%.2f,%.2f)" % [str(pal["state"]), float(reg["stun_t"]), float(reg["x"]), float(reg["y"])]
	)
	# 隔一個身位（1.10 格）放板：絕不應該被砸暈！
	var pal2: Dictionary = st["pallets"][1]
	var p2x := float(pal2["x"]); var p2y := float(pal2["y"])
	var o2 := str(pal2.get("orient", "ew"))
	var n2 := Vector2(1.0, 0.0) if o2 == "ns" else Vector2(0.0, 1.0)
	reg["stun_t"] = 0.0
	reg["x"] = p2x - n2.x * 1.10; reg["y"] = p2y - n2.y * 1.10
	s1["x"] = p2x + n2.x * 0.75; s1["y"] = p2y + n2.y * 0.75
	inps = _idle_inputs(); inps["S1"] = {"interact": true}
	StationRules.step(st, inps, STEP)
	_check(str(pal2["state"]) == "dropped" and float(reg["stun_t"]) <= 0.01, "砸板判定收緊至 0.78 格：隔 1.10 格不被砸暈", "stun=%.2f" % float(reg["stun_t"]))
	# 等暈眩結束後，測試 S1 快速翻板曲線
	reg["stun_t"] = 0.0
	reg["x"] = px - off_a.x * 4.0
	reg["y"] = py - off_a.y * 4.0
	s1["action"] = null
	s1["x"] = px + off_a.x * 0.85
	s1["y"] = py + off_a.y * 0.85
	if not StationRules.can_stand_state(st, float(s1["x"]), float(s1["y"]), 0.22):
		s1["x"] = px + off_a.x
		s1["y"] = py + off_a.y
	inps = _idle_inputs()
	var dvp := Vector2(px - float(s1["x"]), py - float(s1["y"])).normalized()
	inps["S1"] = {"interact": true, "move_x": dvp.x, "move_y": dvp.y}
	StationRules.step(st, inps, STEP)
	var v_act = s1.get("action", null)
	_check(v_act is Dictionary and str(v_act.get("type", "")) == "vault_pallet", "已放倒木板可觸發翻板 vault_pallet", "act=%s pal_state=%s d=%.2f" % [str(v_act), str(pal["state"]), Vector2(float(s1["x"]), float(s1["y"])).distance_to(Vector2(px, py))])

func _test_hit_boost_and_cerberus_lunge_recovery() -> void:
	# 1) 普攻受擊加速 = 2.0s / 1.56x
	var st := StationRules.create_match({"seed": 90, "basement": "nw", "hunter_role": "wave_warden"})
	var reg: Dictionary = StationRules.get_player(st, "R")
	var s1: Dictionary = StationRules.get_player(st, "S1")
	reg["x"] = 28.0
	reg["y"] = 20.0
	s1["x"] = 29.1
	s1["y"] = 20.0
	var seq0 := int(reg.get("atk_seq", 0))
	var inps := _idle_inputs()
	inps["R"] = {"attack": true, "aim": 0.0}
	StationRules.step(st, inps, STEP)
	var seq1 := int(reg.get("atk_seq", 0))
	var boost_t := float(s1.get("boost", 0.0))
	var rec_t := float(reg.get("recovery", 0.0))
	_check(
		str(s1["state"]) == "injured" and absf(boost_t - 2.0) <= 0.05 and seq1 == seq0 + 1 and rec_t >= 3.0,
		"普攻命中：atk_seq+1、受擊加速 2.0s、擦刀 >= 3.0s",
		"state=%s boost=%.2f seq=%d->%d rec=%.2f" % [str(s1["state"]), boost_t, seq0, seq1, rec_t]
	)
	# 實測受擊加速期間 0.5s 位移確實快於常速
	var sx0 := float(s1["x"])
	inps = _idle_inputs()
	inps["S1"] = {"move_x": 1.0, "move_y": 0.0}
	for _i in range(30):
		StationRules.step(st, inps, STEP)
	var d_boost := float(s1["x"]) - sx0
	s1["boost"] = 0.0
	var sx1 := float(s1["x"])
	for _i in range(30):
		StationRules.step(st, inps, STEP)
	var d_norm := float(s1["x"]) - sx1
	_check(d_boost > d_norm * 1.45, "受擊加速實測位移比符合 1.56x（允許牆邊截斷前驗證）", "boost=%.3f norm=%.3f ratio=%.2f" % [d_boost, d_norm, d_boost / maxf(0.001, d_norm)])

	# 2) 三頭犬零階滑模飛掠：-0.5 傷、無受擊加速、完整 3.25s 擦刀
	var st2 := StationRules.create_match({"seed": 91, "basement": "nw", "hunter_role": "cerberus"})
	var reg2: Dictionary = StationRules.get_player(st2, "R")
	var s2: Dictionary = StationRules.get_player(st2, "S1")
	reg2["x"] = 27.0
	reg2["y"] = 20.0
	s2["x"] = 29.8
	s2["y"] = 20.0
	reg2["mark_target"] = "S1"
	reg2["mark_progress"] = 2.5
	reg2["dash_cd"] = 0.0
	inps = _idle_inputs()
	inps["R"] = {"skill1": true, "aim": 0.0}
	StationRules.step(st2, inps, STEP)
	for _i in range(35):
		StationRules.step(st2, _idle_inputs(), STEP)
		if float(s2["hp"]) < 1.99:
			break
	var lunge_rec := float(reg2.get("recovery", 0.0))
	var lunge_boost := float(s2.get("boost", 0.0))
	_check(
		absf(float(s2["hp"]) - 1.5) < 0.01 and lunge_boost <= 0.01 and lunge_rec >= 3.0 and lunge_rec <= 3.35,
		"三頭犬零階飛掠：-0.5 傷、無受擊加速、吃滿 3.25s 擦刀",
		"hp=%.2f boost=%.2f rec=%.2f" % [float(s2["hp"]), lunge_boost, lunge_rec]
	)

func _test_rockwall_stomp_radius_and_knockback() -> void:
	var st := StationRules.create_match({"seed": 92, "basement": "nw", "hunter_role": "wave_warden", "survivor_roles": ["rockwall_guardian", "knight", "sage", "ascetic"]})
	var reg: Dictionary = StationRules.get_player(st, "R")
	var s1: Dictionary = StationRules.get_player(st, "S1")
	# 直線 2 個求生身位內（正前方 2.2 格）：應緩慢平順擊退且進入 6.0s 最小間隔！
	s1["x"] = 27.0
	s1["y"] = 20.0
	s1["facing"] = 0.0
	reg["x"] = 29.2
	reg["y"] = 20.0
	s1["stomp_charges"] = 2.0
	s1["stomp_min_cd"] = 0.0
	var inps := _idle_inputs()
	inps["S1"] = {"skill1": true, "aim": 0.0}
	StationRules.step(st, inps, STEP)
	var cd_ok: bool = float(s1["stomp_min_cd"]) >= 5.8
	var d_step1 := Vector2(float(reg["x"]), float(reg["y"])).distance_to(Vector2(float(s1["x"]), float(s1["y"])))
	for _i in range(36):
		StationRules.step(st, _idle_inputs(), STEP)
	var d_after := Vector2(float(reg["x"]), float(reg["y"])).distance_to(Vector2(float(s1["x"]), float(s1["y"])))
	_check(cd_ok and d_step1 < 2.8 and d_after > 4.4, "磐岩衛士直線踐踏（2求生身位 2.6格 / 6s間隔）：緩慢平順擊退", "cd=%.2f d1=%.2f d_after=%.2f" % [float(s1["stomp_min_cd"]), d_step1, d_after])
	# 超出 2.6 格（正前方 3.1 格）：應不被擊退！
	reg["x"] = 30.1
	reg["y"] = 20.0
	reg["stomp_push"] = null
	s1["stomp_min_cd"] = 0.0
	inps = _idle_inputs()
	inps["S1"] = {"skill1": true, "aim": 0.0}
	StationRules.step(st, inps, STEP)
	for _i in range(36):
		StationRules.step(st, _idle_inputs(), STEP)
	_check(absf(float(reg["x"]) - 30.1) < 0.05 and absf(float(reg["y"]) - 20.0) < 0.05, "磐岩衛士直線踐踏：超出 2.6 格不被波及", "reg=(%.2f,%.2f)" % [float(reg["x"]), float(reg["y"])])

func _test_pickup_chair_rescue_timing_curves() -> void:
	var st := StationRules.create_match({"seed": 93, "basement": "nw", "hunter_role": "cerberus"})
	var reg: Dictionary = StationRules.get_player(st, "R")
	var s1: Dictionary = StationRules.get_player(st, "S1")
	var s2: Dictionary = StationRules.get_player(st, "S2")
	var ch: Dictionary = st["chairs"][0]
	var cx := float(ch["x"])
	var cy := float(ch["y"])
	# 找椅子旁可站點
	var stand := StationRules.Roles.find_safe_stand_pos(st, cx + 0.85, cy, 0.22)
	s1["state"] = "downed"
	s1["hp"] = 0.0
	s1["x"] = stand.x
	s1["y"] = stand.y
	reg["x"] = stand.x
	reg["y"] = stand.y
	var inps := _idle_inputs()
	inps["R"] = {"interact": true}
	StationRules.step(st, inps, STEP)
	var pa = reg.get("action", null)
	_check(pa is Dictionary and str(pa.get("type", "")) == "pickup_downed" and absf(float(pa.get("duration", 0.0)) - 1.40) < 0.02, "牽人鎖定 1.40s 強制動畫", "act=%s" % str(pa))
	for _i in range(90):
		StationRules.step(st, _idle_inputs(), STEP)
	_check(str(reg.get("carrying_id", "")) == "S1", "1.40s 後完成攝縛（carrying_id=S1）")
	# 掛椅 1.20s
	inps = _idle_inputs()
	inps["R"] = {"interact": true}
	StationRules.step(st, inps, STEP)
	var ca = reg.get("action", null)
	_check(ca is Dictionary and str(ca.get("type", "")) == "chair_survivor" and absf(float(ca.get("duration", 0.0)) - 1.20) < 0.02, "掛椅鎖定 1.20s 強制動畫", "act=%s" % str(ca))
	for _i in range(80):
		StationRules.step(st, _idle_inputs(), STEP)
	_check(str(s1["state"]) == "chaired", "1.20s 後 S1 進入 chaired")
	# 救援 0.72s
	s2["x"] = stand.x
	s2["y"] = stand.y
	reg["x"] = stand.x + 3.0
	reg["y"] = stand.y
	inps = _idle_inputs()
	inps["S2"] = {"interact": true}
	StationRules.step(st, inps, STEP)
	var ra = s2.get("action", null)
	_check(ra is Dictionary and str(ra.get("type", "")) == "rescue" and absf(float(ra.get("duration", 0.0)) - 0.72) < 0.02, "救人讀條 0.72s 貼合實戰節奏", "act=%s" % str(ra))
	for _i in range(55):
		var r_inps := _idle_inputs()
		r_inps["S2"] = {"interact": true}
		StationRules.step(st, r_inps, STEP)
		if str(s1["state"]) == "injured":
			break
	_check(str(s1["state"]) == "injured", "0.72s 後 S1 被成功救下進入 injured", "s1_state=%s s2_act=%s" % [str(s1["state"]), str(s2.get("action", null))])

func _test_blink_and_teleport_telegraph_and_cancel() -> void:
	# 瞬閃
	var st := StationRules.create_match({"seed": 94, "basement": "nw", "hunter_role": "cerberus", "hunter_trait": "blink"})
	var reg: Dictionary = StationRules.get_player(st, "R")
	reg["trait_cd"] = 0.0
	reg["x"] = 28.0
	reg["y"] = 20.0
	var inps := _idle_inputs()
	inps["R"] = {"trait": true, "aim": 0.0}
	StationRules.step(st, inps, STEP)
	_check(float(reg["x"]) >= 29.55 and float(reg["x"]) <= 30.25 and float(reg["trait_cd"]) >= 119.0 and st.get("blink_fx", []).size() == 1, "瞬閃收短至 1.75 格（僅穿高牆／板／窗）、寫入持久 blink_fx 並進入 120s 冷卻", "x=%.2f cd=%.1f bfx=%d" % [float(reg["x"]), float(reg["trait_cd"]), st.get("blink_fx", []).size()])

	# 虛空傳送雙端預警 + 暈眩中斷退 CD 至 15s
	var st2 := StationRules.create_match({"seed": 95, "basement": "nw", "hunter_role": "cerberus", "hunter_trait": "teleport"})
	var reg2: Dictionary = StationRules.get_player(st2, "R")
	reg2["trait_cd"] = 0.0
	var m_target: Dictionary = st2["machines"][0]
	inps = _idle_inputs()
	inps["R"] = {"trait": true, "trait_target_id": str(m_target["id"])}
	StationRules.step(st2, inps, STEP)
	var tps: Array = st2.get("teleports", [])
	_check(tps.size() == 1 and absf(float(tps[0]["t_max"]) - 1.6) < 0.05, "虛空傳送生成 1.6s 雙端預警", "tps=%s" % str(tps))
	reg2["stun_t"] = 1.0
	StationRules.step(st2, _idle_inputs(), STEP)
	_check(st2.get("teleports", []).is_empty() and absf(float(reg2["trait_cd"]) - 15.0) < 0.5, "虛空傳送被震暈中斷後清除預警並退 CD 至 15s", "cd=%.1f" % float(reg2["trait_cd"]))

func _test_hay_bale_corner_navigation_no_stuck() -> void:
	# 重現 formal_bo1_s2028 中 S1 在 (16.58, 8.51) hay_bale (16.8, 8.2) 卡死 40 秒的現場！
	var st := StationRules.create_match({"seed": 2028, "basement": "nw", "hunter_role": "cerberus", "survivor_roles": ["rockwall_guardian", "knight", "sage", "ascetic"]})
	var ctrls := StationBots.create_controllers("hard", {"paused_ids": ["R", "S2", "S3", "S4"]})
	var s1: Dictionary = StationRules.get_player(st, "S1")
	var reg: Dictionary = StationRules.get_player(st, "R")
	reg["x"] = 44.0
	reg["y"] = 36.0
	s1["x"] = 16.58
	s1["y"] = 8.51
	var worst_stall := 0.0
	var anchor_pos := Vector2(float(s1["x"]), float(s1["y"]))
	var anchor_t := 0.0
	for _i in range(240):
		StationBots.step_match(st, ctrls, STEP)
		var p := Vector2(float(s1["x"]), float(s1["y"]))
		if s1["action"] != null or p.distance_to(anchor_pos) > 0.35:
			anchor_pos = p
			anchor_t = float(st["time"])
		else:
			worst_stall = maxf(worst_stall, float(st["time"]) - anchor_t)
	var moved := Vector2(float(s1["x"]), float(s1["y"])).distance_to(Vector2(16.58, 8.51))
	var around := ""
	for dy in [-1, 0, 1]:
		var row := ""
		for dx in [-1, 0, 1]:
			row += StationRules.map_tile_at(st, 16 + dx, 8 + dy)
		around += row + "/"
	_check(worst_stall < 1.2 and moved > 2.5, "重現 hay_bale(16.8,8.2) 死角脫困（無震盪、順利走離）", "worst_stall=%.2fs moved=%.2f end=(%.2f,%.2f) intent=%s target_m=%s tiles=%s" % [worst_stall, moved, float(s1["x"]), float(s1["y"]), str(ctrls["S1"].get("intent", "")), str(ctrls["S1"].get("target_m", "")), around])

func _test_wave_warden_lv3_vs_lv5_and_replay_meta() -> void:
	var st := StationRules.create_match({"seed": 96, "basement": "nw", "hunter_role": "wave_warden"})
	var reg: Dictionary = StationRules.get_player(st, "R")
	reg["x"] = 20.5; reg["y"] = 13.5; reg["facing"] = 0.0; reg["qi"] = 3.0; reg["qi_max"] = 3.0
	var inps := _idle_inputs()
	inps["R"] = {"skill1": true, "aim": 0.0}
	StationRules.step(st, inps, STEP)
	for _i in range(18):
		StationRules.step(st, _idle_inputs(), STEP)
		if not st["projectiles"].is_empty():
			break
	var lv3_ok: bool = st["projectiles"].size() == 1 and int(st["projectiles"][0]["level"]) == 3 and absf(float(st["projectiles"][0]["dist_left"]) - 4.2) < 0.35 and absf(float(st["projectiles"][0]["hit_r"]) - 0.36) < 0.03
	_check(lv3_ok, "波紋司 Lv.3 波動：3 身位射程 (4.2)＋細子彈判定 (0.36)", "pjs=%s" % str(st["projectiles"]))
	st["projectiles"].clear()
	reg["presence"] = 2500.0; reg["presence_tier"] = 2; reg["recovery"] = 0.0; reg["wave_cd"] = 0.0; reg["action"] = null; reg["qi"] = 3.0
	inps = _idle_inputs()
	inps["R"] = {"skill1": true, "aim": 0.0}
	StationRules.step(st, inps, STEP)
	for _i in range(18):
		StationRules.step(st, _idle_inputs(), STEP)
		if not st["projectiles"].is_empty():
			break
	var lv5_ok: bool = st["projectiles"].size() == 1 and int(st["projectiles"][0]["level"]) == 5 and float(st["projectiles"][0]["dist_left"]) >= 6.5 and float(st["projectiles"][0]["dist_left"]) <= 7.2 and float(st["projectiles"][0]["hit_r"]) >= 0.50
	_check(lv5_ok, "波紋司 Lv.5 二階質變：收短至 7.0 格射程＋0.54 半徑（遇高牆即停、不貫穿多目標）", "pjs=%s" % str(st["projectiles"]))

func _test_role_based_12grid_spawn_and_decode_accel() -> void:
	var roles := ["rockwall_guardian", "gale_feather", "sage", "ascetic"]
	var cells := StationRules.Roles.bot_pick_survivor_cells(2031, -1, roles)
	var rescuer_mid: bool = int(cells[0]) in [5, 6, 1, 2, 9, 10]
	var kiter_strong: bool = int(cells[1]) in [0, 11, 4, 7]
	_check(rescuer_mid and kiter_strong and cells.size() == 4, "12 格角色分工選點：救人位站中場、遛鬼位站強區角落", "cells=%s" % str(cells))

	var st := StationRules.create_match({"seed": 97, "basement": "nw", "hunter_role": "wave_warden", "survivor_roles": ["base_runner", "base_runner", "base_runner", "base_runner"]})
	var s1: Dictionary = StationRules.get_player(st, "S1")
	var m0: Dictionary = st["machines"][0]
	var stand := StationRules.Roles.find_safe_stand_pos(st, float(m0["x"]) + 0.8, float(m0["y"]), 0.22)
	s1["x"] = stand.x; s1["y"] = stand.y
	# 兩分半（150s）前：基礎 65s/台（10s 內推進 10.0）
	for _i in range(600):
		var di := _idle_inputs()
		di["S1"] = {"interact": true}
		StationRules.step(st, di, STEP)
	var p_early := float(m0["progress"])
	# 兩分半（150s）後：加速為 55s/台（倍率 65/55 ≈ 1.1818×，10s 內推進 ≈ 11.82）
	st["time"] = 155.0
	m0["progress"] = 0.0
	m0["done"] = false
	for _i in range(600):
		var di2 := _idle_inputs()
		di2["S1"] = {"interact": true}
		StationRules.step(st, di2, STEP)
	var p_late := float(m0["progress"])
	var expect_late := 10.0 * (65.0 / 55.0)
	_check(absf(p_early - 10.0) < 0.25 and absf(p_late - expect_late) < 0.30 and absf(float(st["config"]["machine_decode_time"]) - 65.0) < 0.1, "修機速度：基礎 65s/台，150s 後加速為 55s/台", "early=%.2f late=%.2f expect_late=%.2f dt=%.1f" % [p_early, p_late, expect_late, float(st["config"]["machine_decode_time"])])

func _test_survivor_rebalance_suite() -> void:
	# 1) 磐岩衛士 土堡：單人 10s ＋ 小擊退
	var st_b := StationRules.create_match({"seed": 110, "hunter_role": "cerberus", "survivor_roles": ["rockwall_guardian", "base_runner", "base_runner", "base_runner"]})
	var s_rw := StationRules.get_player(st_b, "S1")
	var r_rw := StationRules.get_player(st_b, "R")
	s_rw["x"] = 28.0; s_rw["y"] = 20.0; r_rw["x"] = 29.8; r_rw["y"] = 20.0
	var bi := _idle_inputs(); bi["S1"] = {"skill2": true}
	StationRules.step(st_b, bi, STEP)
	var b_ok: bool = st_b["bastions"].size() == 1 and absf(float(st_b["bastions"][0]["t_left"]) - 10.0) < 0.1 and float(r_rw["x"]) > 30.5
	_check(b_ok, "磐岩衛士土堡：單人 10s＋升起小擊退", "bas=%s rx=%.2f" % [str(st_b["bastions"]), float(r_rw["x"])])

	# 2) 騎士：開局 1.5 精力、盾檔 2.0s、劍擊長距 3.20 且須背身
	var st_k := StationRules.create_match({"seed": 111, "hunter_role": "cerberus", "survivor_roles": ["knight", "base_runner", "base_runner", "base_runner"]})
	var s_k := StationRules.get_player(st_k, "S1")
	var r_k := StationRules.get_player(st_k, "R")
	var init_stam_ok: bool = absf(float(s_k["stamina"]) - 1.5) < 0.01
	s_k["x"] = 28.0; s_k["y"] = 24.5; r_k["x"] = 30.8; r_k["y"] = 24.5; r_k["facing"] = PI # 監管正面盯騎士 → 劍擊無效
	var ki := _idle_inputs(); ki["S1"] = {"skill2": true}
	StationRules.step(st_k, ki, STEP)
	var front_miss: bool = int(r_k.get("knight_slash_hits", 0)) == 0
	s_k["stamina"] = 2.0; s_k["slash_cd"] = 0.0; r_k["facing"] = 0.0 # 監管背對騎士 → 2.8 格命中！
	StationRules.step(st_k, ki, STEP)
	var back_hit: bool = int(r_k.get("knight_slash_hits", 0)) == 1
	_check(init_stam_ok and front_miss and back_hit, "騎士：開局 1.5 精力、劍擊 3.2 格須背身命中（正面落空／背身命中）", "stam=%.2f fm=%s bh=%s" % [float(s_k["stamina"]), str(front_miss), str(back_hit)])

	# 3) 活屍：兩次埋地（第1次 20s、第2次 10s）
	var st_rv := StationRules.create_match({"seed": 112, "hunter_role": "cerberus", "survivor_roles": ["revenant", "base_runner", "base_runner", "base_runner"]})
	var s_rv := StationRules.get_player(st_rv, "S1")
	s_rv["state"] = "downed"; s_rv["hp"] = 0.0
	var rvi := _idle_inputs(); rvi["S1"] = {"skill1": true}
	StationRules.step(st_rv, rvi, STEP)
	var b1_ok: bool = absf(float(s_rv["burrow_t"]) - 20.0) < 0.1 and int(s_rv["burrow_charges"]) == 1
	s_rv["burrowed"] = false; s_rv["burrow_cd"] = 0.0
	StationRules.step(st_rv, rvi, STEP)
	var b2_ok: bool = absf(float(s_rv["burrow_t"]) - 10.0) < 0.1 and int(s_rv["burrow_charges"]) == 0
	_check(b1_ok and b2_ok, "活屍埋地：僅 2 次（第1次 20s、第2次 10s）", "b1=%s b2=%s" % [str(b1_ok), str(b2_ok)])

	# 4) 苦行僧：業力傳遞 1/2/3 條 → 10%/30%/50%
	var st_as := StationRules.create_match({"seed": 113, "hunter_role": "cerberus", "survivor_roles": ["ascetic", "base_runner", "base_runner", "base_runner"]})
	var s_as := StationRules.get_player(st_as, "S1")
	var s_a2 := StationRules.get_player(st_as, "S2")
	s_as["x"] = 28.0; s_as["y"] = 20.0; s_a2["x"] = 30.0; s_a2["y"] = 20.0; s_as["ascetic_bars"] = 3.0
	var ai := _idle_inputs(); ai["S1"] = {"skill2": true}
	StationRules.step(st_as, ai, STEP)
	_check(absf(float(s_a2.get("ascetic_gifted_pct", 0.0)) - 0.50) < 0.01 and absf(float(s_as["ascetic_bars"])) < 0.01, "苦行僧業力傳遞：3 條 → 隊友獲得 50%（10/30/50 規則）", "pct=%.2f left=%.2f" % [float(s_a2.get("ascetic_gifted_pct", 0.0)), float(s_as["ascetic_bars"])])

	# 5) 賢者：遲滯律動牌減速裁決者至 30% 持續 2.0s
	var st_sg := StationRules.create_match({"seed": 114, "hunter_role": "cerberus", "survivor_roles": ["sage", "base_runner", "base_runner", "base_runner"]})
	var s_sg := StationRules.get_player(st_sg, "S1")
	var r_sg := StationRules.get_player(st_sg, "R")
	s_sg["x"] = 28.0; s_sg["y"] = 20.0; r_sg["x"] = 32.0; r_sg["y"] = 20.0; s_sg["sage_charges"] = 1
	var sgi := _idle_inputs(); sgi["S1"] = {"skill3": true}
	StationRules.step(st_sg, sgi, STEP)
	_check(absf(float(r_sg.get("sage_slow_t", 0.0)) - 2.0) < 0.1, "賢者遲滯律動牌：減速裁決者至 30% 持續 2.0s", "slow_t=%.2f" % float(r_sg.get("sage_slow_t", 0.0)))

	# 6) 殘局 30s 未修機／治療報點
	var st_rp := StationRules.create_match({"seed": 115, "hunter_role": "cerberus"})
	var s_rp := StationRules.get_player(st_rp, "S1")
	var r_rp := StationRules.get_player(st_rp, "R")
	s_rp["x"] = 5.0; s_rp["y"] = 5.0; r_rp["x"] = 45.0; r_rp["y"] = 35.0
	s_rp["idle_no_obj_t"] = 30.1; s_rp["reveal_ping_cd"] = 0.0
	StationRules.step(st_rp, _idle_inputs(), STEP)
	_check(st_rp.get("reveal_pings", []).size() >= 1, "殘局 30s 未修機／治療觸發向裁決者報點", "pings=%d" % st_rp.get("reveal_pings", []).size())

	# 7) 波紋司 Lv.3 線段→膠囊體掃描判定（邊緣接觸 hit_r + radius 必命中）
	var st_wv := StationRules.create_match({"seed": 116, "hunter_role": "wave_warden"})
	var r_wv := StationRules.get_player(st_wv, "R")
	var s_wv := StationRules.get_player(st_wv, "S1")
	r_wv["x"] = 20.5; r_wv["y"] = 24.5; r_wv["facing"] = 0.0; r_wv["qi"] = 3.0
	s_wv["x"] = 23.8; s_wv["y"] = 24.5 + 0.48 # 中心距離 0.48 > hit_r(0.36)，但在 hit_r+radius(0.56) 膠囊邊緣內！
	var wi := _idle_inputs(); wi["R"] = {"skill1": true, "aim": 0.0}
	StationRules.step(st_wv, wi, STEP)
	for _i in range(35):
		StationRules.step(st_wv, _idle_inputs(), STEP)
	_check(absf(float(s_wv["hp"]) - 1.0) < 0.01, "波紋司 Lv.3 邊緣接觸（hit_r+radius=0.56）正確出傷，零穿模漏傷", "hp=%.2f" % float(s_wv["hp"]))

func _test_cerberus_aim_head_and_converge() -> void:
	var st := StationRules.create_match({"seed": 120, "hunter_role": "cerberus"})
	var r := StationRules.get_player(st, "R")
	var s1 := StationRules.get_player(st, "S1")
	r["x"] = 22.0; r["y"] = 24.5; r["presence"] = 1200.0; r["presence_tier"] = 1; r["head_cd"] = 0.0
	s1["x"] = 24.5; s1["y"] = 24.5 # 夾在三頭犬與分頭中點之間
	var ci := _idle_inputs(); ci["R"] = {"skill2": true, "skill2_target_pos": Vector2(27.0, 24.5)}
	StationRules.step(st, ci, STEP)
	var placed_ok: bool = st["cerberus_heads"].size() == 1 and absf(float(st["cerberus_heads"][0]["x"]) - 27.0) < 0.5 and absf(float(st["cerberus_heads"][0]["radius"]) - 0.72) < 0.05
	_check(placed_ok, "三頭犬 R 瞄準落點放分頭＋縮小紅圈至 0.72 格", "heads=%s" % str(st["cerberus_heads"]))
	# F 會合：本體與分頭互相前進夾擊中點目標！
	var rx0 := float(r["x"])
	var fi := _idle_inputs(); fi["R"] = {"skill3": true}
	StationRules.step(st, fi, STEP)
	var conv_ok: bool = st["cerberus_heads"].is_empty() and float(r["x"]) >= rx0 + 0.95 and float(s1["hp"]) < 1.99
	_check(conv_ok, "三頭犬 F 會合：本體與分頭互相前進夾擊中點目標並融合", "rx=%.2f->%.2f hp=%.2f" % [rx0, float(r["x"]), float(s1["hp"])])

	# 門不能合修：2 人同時按門，5s 內進度只增加 ~5.0s（而非 10.0s）
	var st_g := StationRules.create_match({"seed": 121, "hunter_role": "cerberus"})
	st_g["gates_powered"] = true
	var g0: Dictionary = st_g["gates"][0]
	var gs1 := StationRules.get_player(st_g, "S1")
	var gs2 := StationRules.get_player(st_g, "S2")
	var gstand := StationRules.Roles.find_safe_stand_pos(st_g, float(g0["x"]), float(g0["y"]) + 0.85, 0.22)
	gs1["x"] = gstand.x; gs1["y"] = gstand.y
	gs2["x"] = gstand.x + 0.1; gs2["y"] = gstand.y
	for _i in range(300):
		var gi := _idle_inputs(); gi["S1"] = {"interact": true}; gi["S2"] = {"interact": true}
		StationRules.step(st_g, gi, STEP)
	_check(absf(float(g0["progress"]) - 5.0) < 0.25 and float(st_g["config"]["gate_open_time"]) >= 15.0, "傳送陣禁合修（雙人 5s 僅增 ~5.0s）且開門時間 >= 15s", "gp=%.2f got=%.1f" % [float(g0["progress"]), float(st_g["config"]["gate_open_time"])])

	# 掙扎系統：攝縛滿 10.0s 自動脫困受傷並震暈裁決者 2.8s（不額外給無敵與加速！）
	var st_st := StationRules.create_match({"seed": 122, "hunter_role": "cerberus"})
	var sr := StationRules.get_player(st_st, "R")
	var ss := StationRules.get_player(st_st, "S1")
	sr["x"] = 24.0; sr["y"] = 24.5; ss["x"] = 24.0; ss["y"] = 24.5
	ss["state"] = "carried"; sr["carrying_id"] = "S1"; ss["struggle"] = 9.85
	for _i in range(20):
		StationRules.step(st_st, _idle_inputs(), STEP)
	_check(sr["carrying_id"] == null and str(ss["state"]) == "injured" and float(sr["stun_t"]) >= 2.4 and float(ss["invuln"]) <= 0.01 and float(ss["boost"]) <= 0.01 and absf(float(st_st["config"]["struggle_max"]) - 10.0) < 0.01, "掙扎系統：攝縛 10s 滿條自動掙脫受傷＋震暈裁決者 2.8s（無多餘無敵與加速）", "car=%s st=%s stun=%.2f inv=%.2f bst=%.2f max=%.1f" % [str(sr["carrying_id"]), str(ss["state"]), float(sr["stun_t"]), float(ss["invuln"]), float(ss["boost"]), float(st_st["config"]["struggle_max"])])

	# 氣球刀不擦刀 + 砍牆彈刀（1.45s 硬直）
	var st_bl := StationRules.create_match({"seed": 123, "hunter_role": "wave_warden"})
	var rb := StationRules.get_player(st_bl, "R")
	var sb1 := StationRules.get_player(st_bl, "S1")
	var sb2 := StationRules.get_player(st_bl, "S2")
	rb["x"] = 24.0; rb["y"] = 13.5; rb["facing"] = 0.0
	sb1["state"] = "carried"; rb["carrying_id"] = "S1"; sb1["x"] = 24.0; sb1["y"] = 13.5
	sb2["state"] = "healthy"; sb2["hp"] = 2.0; sb2["x"] = 25.0; sb2["y"] = 13.5
	var bi := _idle_inputs(); bi["R"] = {"attack": true, "aim": 0.0}
	StationRules.step(st_bl, bi, STEP)
	_check(absf(float(sb2["hp"]) - 1.0) < 0.01 and float(rb["recovery"]) <= 0.01, "氣球刀不擦刀：攝縛命中不進擦刀硬直", "hp=%.2f rec=%.2f" % [float(sb2["hp"]), float(rb["recovery"])])
	rb["carrying_id"] = null; rb["recovery"] = 0.0
	rb["x"] = 20.1; rb["y"] = 16.5; rb["facing"] = 0.0 # 面朝高牆 '#' (21, 16)
	StationRules.step(st_bl, bi, STEP)
	_check(float(rb["recovery"]) >= 1.35 and float(rb["recovery"]) <= 1.50, "彈刀機制：揮刀命中建築牆體觸發 1.45s 彈刀硬直", "rec=%.2f" % float(rb["recovery"]))

	# 禁同時踩板＋翻板互斥、翻窗/板震懾近距 (<=1.30 格)、椅子淘汰後消失禁用
	var st_mx := StationRules.create_match({"seed": 124, "hunter_role": "wave_warden"})
	var rm := StationRules.get_player(st_mx, "R")
	var sm := StationRules.get_player(st_mx, "S1")
	var pal_m: Dictionary = st_mx["pallets"][0]
	pal_m["state"] = "dropped"
	var off_m := Vector2(0.75, 0.0) if str(pal_m.get("orient", "ew")) == "ns" else Vector2(0.0, 0.75)
	rm["x"] = float(pal_m["x"]) + off_m.x; rm["y"] = float(pal_m["y"]) + off_m.y
	sm["x"] = float(pal_m["x"]) - off_m.x; sm["y"] = float(pal_m["y"]) - off_m.y
	var dvm := (Vector2(float(pal_m["x"]), float(pal_m["y"])) - Vector2(float(sm["x"]), float(sm["y"]))).normalized()
	StationRules.step(st_mx, {"R": {"interact": true}, "S1": {"interact": true, "move_x": dvm.x, "move_y": dvm.y}}, STEP)
	var r_brk: bool = rm["action"] != null and str(rm["action"]["type"]) == "break_pallet"
	var s_vlt: bool = sm["action"] != null and str(sm["action"]["type"]) == "vault_pallet"
	_check(not (r_brk and s_vlt), "踩板與翻板互斥：禁止同時踩碎與翻越同一塊板", "r_brk=%s s_vlt=%s" % [str(r_brk), str(s_vlt)])

	var ch_m: Dictionary = st_mx["chairs"][0]
	sm["state"] = "chaired"; sm["chair_id"] = ch_m["id"]; sm["chair_time"] = 59.9; ch_m["occupant"] = "S1"
	StationRules.step(st_mx, _idle_inputs(), 0.2)
	_check(bool(ch_m.get("broken", false)) and StationRules.find_chair_near(st_mx, rm, false) == null or str(StationRules.find_chair_near(st_mx, rm, false).get("id", "")) != str(ch_m["id"]), "椅子淘汰後消失禁用（非地下室尖刺 broken=true）", "broken=%s" % str(ch_m.get("broken", false)))

func _test_replay_audit_excludes_stomp_push_forced_move() -> void:
	# 回歸測試：磐岩衛士【直線踐踏】把裁決者緩慢擊退時，裁決者同時處於 0.55s 恢復硬直。
	# 此位移是 step_roles 的外力推動（stomp_push），不是裁決者自行移動 → ReplayIO 不得誤報 RECOVERY_VIOLATION；
	# 但真正的「硬直中自行移動」仍必須被偵測到（正對照）。
	var st := StationRules.create_match({"seed": 92, "basement": "nw", "hunter_role": "wave_warden", "survivor_roles": ["rockwall_guardian", "knight", "sage", "ascetic"]})
	var reg: Dictionary = StationRules.get_player(st, "R")
	var s1: Dictionary = StationRules.get_player(st, "S1")
	s1["x"] = 27.0
	s1["y"] = 20.0
	s1["facing"] = 0.0
	reg["x"] = 29.2
	reg["y"] = 20.0
	reg["recovery"] = 0.0
	reg["action"] = null
	reg["stomp_push"] = null
	s1["stomp_charges"] = 2.0
	s1["stomp_min_cd"] = 0.0
	var rep := ReplayIO.new()
	rep.begin(st, "hunter", "normal", false, 0)
	var inps := _idle_inputs()
	inps["S1"] = {"skill1": true, "aim": 0.0}
	var start_pos := Vector2(float(reg["x"]), float(reg["y"]))
	var pushed_during_rec := 0.0
	var max_step_during_rec := 0.0
	var prev_pos := start_pos
	for i in range(42):
		StationRules.step(st, inps if i == 0 else _idle_inputs(), STEP)
		rep.observe_tick(st, inps if i == 0 else _idle_inputs(), STEP, {})
		var cur_pos := Vector2(float(reg["x"]), float(reg["y"]))
		var step_d := cur_pos.distance_to(prev_pos)
		if float(reg.get("recovery", 0.0)) > 0.05 and step_d > 0.001:
			pushed_during_rec += step_d
			max_step_during_rec = maxf(max_step_during_rec, step_d)
		prev_pos = cur_pos
	var rec_anoms_phase1 := 0
	for an in rep.get_anomalies():
		if str(an.get("code", "")) == "RECOVERY_VIOLATION":
			rec_anoms_phase1 += 1
	var moved_total := Vector2(float(reg["x"]), float(reg["y"])).distance_to(start_pos)
	_check(pushed_during_rec > 2.0 and max_step_during_rec > 0.05 and max_step_during_rec < 0.2 and rec_anoms_phase1 == 0,
		"回放稽核：磐岩踐踏緩慢擊退（硬直中受外力位移）不誤報 RECOVERY_VIOLATION",
		"moved=%.2f pushed_rec=%.2f max_step=%.3f anoms=%d" % [moved_total, pushed_during_rec, max_step_during_rec, rec_anoms_phase1])
	# 正對照：硬直中由裁決者自行位移 0.10 格（非 stomp_push）仍必須被抓到
	reg["x"] = 29.2
	reg["y"] = 20.0
	reg["stomp_push"] = null
	reg["action"] = null
	reg["stun_t"] = 0.0
	reg["recovery"] = 1.0
	StationRules.step(st, _idle_inputs(), STEP)
	rep.observe_tick(st, _idle_inputs(), STEP, {})
	reg["x"] = 29.3
	StationRules.step(st, _idle_inputs(), STEP)
	rep.observe_tick(st, _idle_inputs(), STEP, {})
	var rec_anoms_phase2 := 0
	for an in rep.get_anomalies():
		if str(an.get("code", "")) == "RECOVERY_VIOLATION":
			rec_anoms_phase2 += 1
	_check(rec_anoms_phase2 == 1, "回放稽核：裁決者硬直中自行移動 0.10 格仍會觸發 RECOVERY_VIOLATION（正對照）", "anoms=%d" % rec_anoms_phase2)

func _test_bots_timber_wall_unstuck_and_wave_machine_pick() -> void:
	# 回歸 1：3D 實體 angled_timber_wall (11.5,29.0) rot 0.52 的細長端點落在 0.06~0.20 之間，
	# 裁決者卡在 (10.612,29.217) 時舊版脫困掃描只從 0.40 取樣 → 誤判 +y 暢通而永久頂牆。
	# 新版加入 0.10/0.22 近場取樣後，必須選出真正能連續往前走的方向。
	var st := StationRules.create_match({"seed": 101, "basement": "nw", "hunter_role": "wave_warden", "survivor_roles": ["knight", "gale_feather", "sage", "ascetic"]})
	var actor: Dictionary = StationRules.get_player(st, "R")
	var sx := 10.612
	var sy := 29.217
	actor["x"] = sx
	actor["y"] = sy
	var mem := {"cfg": StationBots._diff_cfg("hard"), "nav_map_key": "", "stall_pos": Vector2(sx, sy), "stall_origin": Vector2(sx, sy), "stall_t": float(st["time"]) - 1.0, "stall_count": 0, "unstuck_until": -99.0}
	var nav_r: Dictionary = StationBots._nav_step(st, actor, 20.5, 22.5, mem, 3, 4, Vector2i(-1, -1), 0.35)
	var udir: Vector2 = nav_r["dir"]
	var rr: float = float(st["config"]["radius"])
	var px := sx
	var py := sy
	var ok_moves := 0
	for _i in range(12):
		var nx: float = px + udir.x * 0.09
		var ny: float = py + udir.y * 0.09
		if StationRules.can_stand_state(st, nx, ny, rr) and StationRules._can_body_stand(st, actor, nx, ny, rr):
			px = nx
			py = ny
			ok_moves += 1
		else:
			break
	var moved := Vector2(px, py).distance_to(Vector2(sx, sy))
	_check(ok_moves >= 8 and moved > 0.6, "Bot 脫困：斜木牆端點 (10.61,29.22) 不再選中近場即撞牆的方向（可連續走出 >0.6 格）", "dir=(%.2f,%.2f) ok=%d moved=%.2f" % [udir.x, udir.y, ok_moves, moved])

	# 回歸 2：波紋司烈波 (49.5,3.5) r=2.05 覆蓋封印石 M2；賢者 S3 在圈外邊緣 (49.2,6.0)。
	# 舊版烈波懲罰僅 +28，被合修 +14 與分路權重抵銷 → 逃出圈外立刻又選回 M2，在圈邊 2 拍來回抽搐 7 秒。
	# 新版必須改選其他未受烈波覆蓋的封印石。
	st = StationRules.create_match({"seed": 101, "basement": "se", "hunter_role": "wave_warden", "survivor_roles": ["knight", "gale_feather", "sage", "ascetic"]})
	var sage: Dictionary = StationRules.get_player(st, "S3")
	sage["x"] = 49.2
	sage["y"] = 6.01
	for m in st["machines"]:
		m["workers"] = 1 if str(m["id"]) in ["M4", "M5"] else 0
	st["zone_waves"] = [{"target_kind": "machine", "target_id": "M2", "x": 49.5, "y": 3.5, "radius": 2.05, "telegraph": 0.0, "telegraph_max": 0.55, "t_left": 6.0, "tier2_regress": true}]
	var pick_mem := {"target_m": ""}
	var picked = StationBots._pick_machine(st, sage, pick_mem)
	var picked_id: String = str((picked as Dictionary).get("id", "")) if picked != null else ""
	var pick_mem2 := {"target_m": "M2"}
	var picked2 = StationBots._pick_machine(st, sage, pick_mem2)
	var picked_id2: String = str((picked2 as Dictionary).get("id", "")) if picked2 != null else ""
	_check(picked_id != "" and picked_id != "M2" and picked_id2 != "" and picked_id2 != "M2",
		"Bot 選機：烈波覆蓋中的封印石（M2）即使無目標或原目標是 M2 也必須讓位給其他封印石",
		"picked=%s picked_from_M2=%s" % [picked_id, picked_id2])

func _test_bots_low_wall_nav_and_flee_anchor() -> void:
	# 回歸 1：薄矮牆／窗格內的目標（倒地者躺在牆格空隙內）— 舊版目標鄰格挑「離起點最近」＝自己這側（即起點格），
	# 提前早退成「直直往牆推」永久卡死。新版改挑「靠目標實體位置那側」的鄰格，必須繞牆到達目標所在側。
	var st := StationRules.create_match({"seed": 103, "hunter_role": "wave_warden", "survivor_roles": ["revenant", "rockwall_guardian", "sage", "ascetic"]})
	var reg: Dictionary = StationRules.get_player(st, "R")
	reg["x"] = 50.22
	reg["y"] = 22.60
	var mem := {"cfg": StationBots._diff_cfg("hard"), "nav_map_key": ""}
	var nav_a: Dictionary = StationBots._nav_step(st, reg, 50.96, 22.60, mem, 7, 9, Vector2i(-1, -1), 0.35)
	var dir_a: Vector2 = nav_a["dir"]
	var path_a: Array = mem.get("path", [])
	var goal_a: Vector2i = path_a[path_a.size() - 1] if path_a.size() > 0 else Vector2i(-9, -9)
	var ok_a: bool = dir_a.x < -0.2 and goal_a == Vector2i(51, 22)
	_check(ok_a, "Bot 尋路：矮牆格內目標 (50.96,22.60) 改繞到目標側 (51,22)，不直推 East 撞牆", "dir=(%.2f,%.2f) goal=%s len=%d" % [dir_a.x, dir_a.y, str(goal_a), path_a.size()])

	st = StationRules.create_match({"seed": 102, "hunter_role": "cerberus", "survivor_roles": ["revenant", "gale_feather", "sage", "ascetic"]})
	reg = StationRules.get_player(st, "R")
	reg["x"] = 7.78
	reg["y"] = 36.62
	mem = {"cfg": StationBots._diff_cfg("hard"), "nav_map_key": ""}
	var nav_b: Dictionary = StationBots._nav_step(st, reg, 7.14, 36.62, mem, 7, 9, Vector2i(-1, -1), 0.35)
	var dir_b: Vector2 = nav_b["dir"]
	var path_b: Array = mem.get("path", [])
	var goal_b: Vector2i = path_b[path_b.size() - 1] if path_b.size() > 0 else Vector2i(-9, -9)
	var ok_b: bool = dir_b.x > -0.2 and path_b.size() > 0 and goal_b == Vector2i(6, 36)
	_check(ok_b, "Bot 尋路：窗格西側目標 (7.14,36.62) 改繞到西側 (6,36)，不直推 West 頂窗牆", "dir=(%.2f,%.2f) goal=%s len=%d" % [dir_b.x, dir_b.y, str(goal_b), path_b.size()])

	# 回歸 2：flee 錨點不可落在封死地下室（可站但無路可達）。舊版 _pick_kite_anchor 扇形備選回傳 (2.5,2.5)
	# → Dijkstra 回空路徑 → _nav_step 底部回傳零向量 → S4 在窗邊原地站 2.75 秒被裁決者追上。
	# 新版錨點必須可達（_tile_reach_open 為真），且無有效錨點時 step_survivor 必須改走直線逃逸、絕不回零向量。
	st = StationRules.create_match({"seed": 101, "hunter_role": "cerberus", "survivor_roles": ["revenant", "rockwall_guardian", "knight", "ascetic"]})
	var s4: Dictionary = StationRules.get_player(st, "S4")
	reg = StationRules.get_player(st, "R")
	s4["x"] = 5.46; s4["y"] = 9.92; s4["state"] = "injured"; s4["hp"] = 1.0
	reg["x"] = 5.66; reg["y"] = 10.30
	var anchor: Vector2 = StationBots._pick_kite_anchor(st, 5.46, 9.92, 5.66, 10.30)
	var anchor_ok: bool = anchor.x >= 0.0 and StationBots._tile_reach_open(st, 5.46, 9.92, anchor.x, anchor.y)
	var sealed_ok: bool = not StationBots._tile_reach_open(st, 5.46, 9.92, 2.5, 2.5)
	_check(anchor_ok and sealed_ok, "Bot 拉點：flee 錨點不得落在封死地下室 (2.5,2.5)，必須是可實際走到的格", "anchor=(%.2f,%.2f) sealed_reachable=%s" % [anchor.x, anchor.y, str(not sealed_ok)])
	var ctrls := StationBots.create_controllers("hard", {"paused_ids": ["R", "S1", "S2", "S3"]})
	var m4: Dictionary = ctrls["S4"]
	m4["flee_goal"] = Vector2(-1, -1)
	var inp_f: Dictionary = StationBots.step_survivor(st, s4, m4)
	var fv := Vector2(float(inp_f.get("move_x", 0.0)), float(inp_f.get("move_y", 0.0)))
	_check(str(m4.get("intent", "")) == "flee" and (fv.length() > 0.5 or bool(inp_f.get("interact", false))),
		"Bot 逃逸：無有效錨點時改走背離裁決者的暢通方向，不回傳零向量原地發呆", "intent=%s move=(%.2f,%.2f)" % [str(m4.get("intent", "")), fv.x, fv.y])
	# 錨點路徑確認：舊版 (2.5,2.5) 空路徑；新版錨點非空路徑（可經窗 W1 翻窗逃離）。
	var test_mem := {"cfg": StationBots._diff_cfg("hard"), "nav_map_key": ""}
	var nav_f: Dictionary = StationBots._nav_step(st, s4, anchor.x, anchor.y, test_mem, 3, 4, Vector2i(-1, -1), 0.35)
	var fp: Array = test_mem.get("path", [])
	_check(fp.size() > 0 and (Vector2(nav_f["dir"]).length() > 0.05 or bool(nav_f["interact"])),
		"Bot 逃逸：新錨點實際產生非空路徑（不再落在封死區回空清單）", "path_len=%d first=%s" % [fp.size(), str(fp[0]) if fp.size() > 0 else "-"])
