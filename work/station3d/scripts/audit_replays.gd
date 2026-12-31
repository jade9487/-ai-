extends SceneTree
## 全自動實戰抓蟲審計腳本（利用 ReplayIO v2 黑盒子對多場景壓測並列出所有抓到的 Bug！）
## 執行：Godot --headless --path work/station3d --script res://scripts/audit_replays.gd

const ReplayIO = preload("res://scripts/replay_io.gd")
const StationRoles = preload("res://scripts/roles.gd")
const STEP := 1.0 / 60.0

func _init() -> void:
	var total_anoms := 0
	var summary_counts: Dictionary = {}

	print("============================================================")
	print(" [AUDIT v2] 啟動對局黑盒子自動抓蟲審計（6 大對抗壓測＋6 場完整對局）")
	print("============================================================")

	# 場景 1a：裁決者掛人後「對側站樁守屍不揮刀」（測無杖活屍）
	total_anoms += _run_camp_scenario("S1a_對側站樁_無杖活屍", "wave_warden",
		["revenant", "rockwall_guardian", "knight", "base_runner"], false, 0, 1.15, summary_counts)

	# 場景 1b：裁決者掛人後「同側貼臉站樁守屍不揮刀」（最嚴苛！抓 bait_t 抽搐取消＆實體卡位！）
	total_anoms += _run_camp_scenario("S1b_同側貼臉站樁_無杖", "wave_warden",
		["revenant", "rockwall_guardian", "knight", "base_runner"], false, 0, -1.15, summary_counts)

	# 場景 2：裁決者掛人後「同側貼臉站樁不揮刀」（活屍有 2 根法杖！）
	total_anoms += _run_camp_scenario("S2_同側站樁_有杖活屍", "wave_warden",
		["revenant", "rockwall_guardian", "knight", "base_runner"], false, 2, -1.15, summary_counts)

	# 場景 3：裁決者掛人後「主動站同側 1.15 格見人就揮刀」（實戰真守屍！）
	total_anoms += _run_camp_scenario("S3_同側揮刀硬守_磐岩", "wave_warden",
		["rockwall_guardian", "knight", "base_runner", "base_runner"], true, 0, -1.15, summary_counts)

	# 場景 4：裁決者站在椅子與活屍之間 4.0 格攔截（測活屍會不會進不了法杖距離又不去救！）
	total_anoms += _run_intercept_scenario("S4_4格外攔截_活屍有杖", summary_counts)

	# 場景 5：地下室 VIP 守屍（NW 地下室掛人，測隊友敢不敢下樓救人／會不會在窄梯卡死！）
	total_anoms += _run_basement_camp_scenario("S5_地下室VIP守屍", summary_counts)

	# 場景 6：波紋司烈波全景指定全場 7 座封印石＋2 座傳送陣壓測（零吞鍵、必生烈波！）
	total_anoms += _run_zone_wave_aim_audit("S6_烈波指定全機與傳送陣", summary_counts)

	# 場景 6：6 場完整 1v4 Bot 實戰（波紋司×3 + 三頭犬×3，雙地下室＋12 格區域選點）
	var matchups := [
		[101, "wave_warden", "nw"],
		[102, "wave_warden", "se"],
		[103, "wave_warden", "nw"],
		[201, "cerberus", "se"],
		[202, "cerberus", "nw"],
		[203, "cerberus", "se"]
	]
	for m in matchups:
		total_anoms += _run_full_match_audit(int(m[0]), str(m[1]), str(m[2]), summary_counts)

	print("============================================================")
	print(" [AUDIT SUMMARY] 總計抓到異常：%d 筆 | 分類：%s" % [total_anoms, str(summary_counts)])
	print("============================================================")
	quit(0 if total_anoms == 0 else 1)

func _tally(anoms: Array, summary_counts: Dictionary) -> int:
	for a in anoms:
		var code: String = str(a["code"])
		summary_counts[code] = int(summary_counts.get(code, 0)) + 1
	return anoms.size()

func _print_anoms(tag: String, anoms: Array, extra: String = "") -> void:
	print("[AUDIT] %-24s | anomalies=%2d | %s" % [tag, anoms.size(), extra])
	for i in range(mini(anoms.size(), 6)):
		var a: Dictionary = anoms[i]
		print("   -> [%s] t=%.1fs %s (%s): %s" % [str(a["severity"]), float(a["t"]), str(a["code"]), str(a["actor"]), str(a["msg"])])

func _run_camp_scenario(tag: String, h_role: String, s_roles: Array, hunter_swings: bool, rev_staves: int, camp_dx: float, summary_counts: Dictionary) -> int:
	var st := StationRules.create_match({"seed": 42, "basement": "nw", "hunter_role": h_role, "survivor_roles": s_roles})
	var ctrls := StationBots.create_controllers("hard")
	var reg := StationRules.regulator_of(st)
	var slist := StationRules.survivor_list(st)
	# 把 S4 掛上中場 C6 (24.5, 21.5)
	var ch: Dictionary = {}
	for c in st["chairs"]:
		if str(c["id"]) == "C6":
			ch = c
			break
	slist[3]["state"] = "chaired"
	slist[3]["chair_id"] = ch["id"]
	slist[3]["chair_count"] = 1
	slist[3]["x"] = ch["x"]; slist[3]["y"] = ch["y"]
	ch["occupant"] = slist[3]["id"]
	# 裁決者貼臉站在椅子旁（camp_dx=-1.15 為同側擋路守屍，+1.15 為對側守屍）
	reg["x"] = float(ch["x"]) + camp_dx
	reg["y"] = float(ch["y"]) + 0.15
	# 3 名隊友從 12~16 格處出發
	slist[0]["x"] = 12.5; slist[0]["y"] = 21.5
	slist[0]["staff_charges"] = rev_staves
	slist[1]["x"] = 36.5; slist[1]["y"] = 21.5
	slist[2]["x"] = 24.5; slist[2]["y"] = 9.5

	var rep := ReplayIO.new()
	rep.begin(st, "regulator", "hard", false, -1)
	var rescued := false
	for _t in range(42 * 60):
		if st["phase"] != "playing":
			break
		var inps := {}
		var intents := {"R": "camp"}
		var r_inp := {"move_x": 0.0, "move_y": 0.0}
		if hunter_swings:
			# 模擬真人看到有人進刀圈就揮刀
			for s in slist:
				if s["state"] in ["healthy", "injured"] and StationRules._dist(reg["x"], reg["y"], s["x"], s["y"]) <= 2.15:
					r_inp["aim"] = atan2(float(s["y"]) - float(reg["y"]), float(s["x"]) - float(reg["x"]))
					r_inp["attack"] = true
					break
		inps["R"] = r_inp
		for s in slist:
			inps[s["id"]] = StationBots.step_survivor(st, s, ctrls[s["id"]])
			intents[s["id"]] = str(ctrls[s["id"]].get("intent", ""))
		StationRules.step(st, inps, STEP)
		rep.observe_tick(st, inps, STEP, intents)
		if int(st["stats"]["rescues"]) > 0:
			rescued = true
			break
	var anoms := rep.get_anomalies()
	if not rescued:
		anoms.append({"t": st["time"], "tick": st["tick"], "code": "RESCUE_FAILED", "severity": "CRITICAL", "actor": "S1",
			"msg": "42 秒內竟無人成功救下 S4！chair_time=%.1fs S1=(%.1f,%.1f) S2=(%.1f,%.1f)" % [
				float(slist[3]["chair_time"]), float(slist[0]["x"]), float(slist[0]["y"]), float(slist[1]["x"]), float(slist[1]["y"])
			]})
	_print_anoms(tag, anoms, "rescued=%s t=%.1fs" % [str(rescued), float(st["time"])])
	return _tally(anoms, summary_counts)

func _run_intercept_scenario(tag: String, summary_counts: Dictionary) -> int:
	var st := StationRules.create_match({"seed": 55, "basement": "nw", "hunter_role": "wave_warden", "survivor_roles": ["revenant", "rockwall_guardian", "knight", "base_runner"]})
	var ctrls := StationBots.create_controllers("hard")
	var reg := StationRules.regulator_of(st)
	var slist := StationRules.survivor_list(st)
	var ch: Dictionary = {}
	for c in st["chairs"]:
		if str(c["id"]) == "C6":
			ch = c
			break
	slist[3]["state"] = "chaired"; slist[3]["chair_id"] = ch["id"]; slist[3]["chair_count"] = 1
	slist[3]["x"] = ch["x"]; slist[3]["y"] = ch["y"]; ch["occupant"] = slist[3]["id"]
	# 裁決者主動站在椅子西側 4.5 格攔截活屍！
	reg["x"] = 20.5; reg["y"] = 21.5
	slist[0]["x"] = 13.5; slist[0]["y"] = 21.5
	slist[1]["x"] = 45.5; slist[1]["y"] = 21.5
	slist[2]["x"] = 45.5; slist[2]["y"] = 10.5
	var rep := ReplayIO.new()
	rep.begin(st, "regulator", "hard", false, -1)
	var rescued := false
	for _t in range(42 * 60):
		if st["phase"] != "playing":
			break
		var inps := {}
		# 裁決者跟著活屍走但站在 1.5 格貼身施壓不主動走遠
		var d0 := StationRules._dist(reg["x"], reg["y"], slist[0]["x"], slist[0]["y"])
		var r_inp := {}
		if d0 <= 2.15 and slist[0]["state"] in ["healthy", "injured"]:
			r_inp = {"aim": atan2(float(slist[0]["y"]) - float(reg["y"]), float(slist[0]["x"]) - float(reg["x"])), "attack": true}
		elif d0 < 6.5 and StationRules._dist(reg["x"], reg["y"], float(ch["x"]), float(ch["y"])) < 6.5:
			var idir := StationBots._bfs_step_dir(st, float(reg["x"]), float(reg["y"]), float(slist[0]["x"]), float(slist[0]["y"]), ctrls["R"], false)
			r_inp = {"move_x": idir.x, "move_y": idir.y, "aim": atan2(float(slist[0]["y"]) - float(reg["y"]), float(slist[0]["x"]) - float(reg["x"]))}
		inps["R"] = r_inp
		for s in slist:
			inps[s["id"]] = StationBots.step_survivor(st, s, ctrls[s["id"]])
		StationRules.step(st, inps, STEP)
		rep.observe_tick(st, inps, STEP)
		if int(st["stats"]["rescues"]) > 0:
			rescued = true
			break
	var anoms := rep.get_anomalies()
	if not rescued:
		anoms.append({"t": st["time"], "tick": st["tick"], "code": "RESCUE_FAILED", "severity": "CRITICAL", "actor": "S1",
			"msg": "裁決者前頂 4.5 格攔截，42 秒內無人救下 S4！chair_time=%.1fs" % float(slist[3]["chair_time"])})
	_print_anoms(tag, anoms, "rescued=%s t=%.1fs" % [str(rescued), float(st["time"])])
	return _tally(anoms, summary_counts)

func _run_basement_camp_scenario(tag: String, summary_counts: Dictionary) -> int:
	var st := StationRules.create_match({"seed": 66, "basement": "nw", "hunter_role": "wave_warden", "survivor_roles": ["revenant", "rockwall_guardian", "knight", "base_runner"]})
	var ctrls := StationBots.create_controllers("hard")
	var reg := StationRules.regulator_of(st)
	var slist := StationRules.survivor_list(st)
	var ch: Dictionary = {}
	for c in st["chairs"]:
		if str(c["id"]) == "BN1":
			ch = c
			break
	slist[3]["state"] = "chaired"; slist[3]["chair_id"] = ch["id"]; slist[3]["chair_count"] = 1
	slist[3]["x"] = ch["x"]; slist[3]["y"] = ch["y"]; ch["occupant"] = slist[3]["id"]
	reg["x"] = 3.5; reg["y"] = 2.5
	slist[0]["x"] = 10.5; slist[0]["y"] = 10.5
	slist[1]["x"] = 12.5; slist[1]["y"] = 10.5
	slist[2]["x"] = 26.5; slist[2]["y"] = 20.5
	var rep := ReplayIO.new()
	rep.begin(st, "regulator", "hard", false, -1)
	var rescued := false
	for _t in range(42 * 60):
		if st["phase"] != "playing":
			break
		var inps := {"R": {"move_x": 0.0, "move_y": 0.0}}
		for s in slist:
			inps[s["id"]] = StationBots.step_survivor(st, s, ctrls[s["id"]])
		StationRules.step(st, inps, STEP)
		rep.observe_tick(st, inps, STEP)
		if int(st["stats"]["rescues"]) > 0:
			rescued = true
			break
	var anoms := rep.get_anomalies()
	if not rescued:
		anoms.append({"t": st["time"], "tick": st["tick"], "code": "RESCUE_FAILED", "severity": "CRITICAL", "actor": "S1",
			"msg": "地下室 VIP 站樁守屍 42 秒無人救下！chair_time=%.1fs" % float(slist[3]["chair_time"])})
	_print_anoms(tag, anoms, "rescued=%s t=%.1fs" % [str(rescued), float(st["time"])])
	return _tally(anoms, summary_counts)

func _run_zone_wave_aim_audit(tag: String, summary_counts: Dictionary) -> int:
	var st := StationRules.create_match({"seed": 88, "basement": "nw", "hunter_role": "wave_warden"})
	var reg := StationRules.regulator_of(st)
	var rep := ReplayIO.new()
	rep.begin(st, "regulator", "hard", false, -1)
	reg["presence"] = 2500.0
	reg["presence_tier"] = 2
	st["gates_powered"] = true
	var tgts: Array = StationRoles.list_zone_wave_targets(st, true)
	var ok_cnt := 0
	for t in tgts:
		var tid: String = str(t["id"])
		reg["zone_wave_cd"] = 0.0
		reg["recovery"] = 0.0
		reg["action"] = null
		st["zone_waves"].clear()
		StationRules.step(st, {"R": {"skill2": true, "skill2_target_id": tid}}, STEP)
		# 等待 0.40s 前搖結束
		for _i in range(30):
			StationRules.step(st, {"R": {}}, STEP)
		var spawned: bool = (st["zone_waves"].size() == 1 and str(st["zone_waves"][0]["target_id"]) == tid)
		if spawned:
			ok_cnt += 1
		else:
			rep.log_input(st, "R", "zone_wave_" + tid, "dropped:no_zone_spawned")
	var anoms := rep.get_anomalies()
	_print_anoms(tag, anoms, "targeted=%d/%d" % [ok_cnt, tgts.size()])
	return _tally(anoms, summary_counts)

func _run_full_match_audit(seed_v: int, h_role: String, bside: String, summary_counts: Dictionary) -> int:
	var sc := StationRoles.bot_pick_survivor_cells(seed_v)
	var hc := StationRoles.bot_pick_hunter_cell(sc, seed_v)
	var st := StationRules.create_match({
		"seed": seed_v, "basement": bside,
		"hunter_role": h_role,
		"survivor_roles": ["revenant", "rockwall_guardian", "knight", "base_runner"],
		"surv_cells": sc, "hunter_cell": hc
	})
	var ctrls := StationBots.create_controllers("hard")
	var rep := ReplayIO.new()
	rep.begin(st, "regulator", "hard", true, -1)
	var ticks := 0
	while st["phase"] == "playing" and ticks < 37000:
		var inps := {}
		var intents := {}
		inps["R"] = StationBots.step_regulator(st, ctrls["R"])
		intents["R"] = str(ctrls["R"].get("intent", ""))
		for s in StationRules.survivor_list(st):
			inps[s["id"]] = StationBots.step_survivor(st, s, ctrls[s["id"]])
			intents[s["id"]] = str(ctrls[s["id"]].get("intent", ""))
		StationRules.step(st, inps, STEP)
		rep.observe_tick(st, inps, STEP, intents)
		ticks += 1
	var anoms := rep.get_anomalies()
	var tag := "M_%s_%s_s%d" % [h_role.substr(0, 4), bside, seed_v]
	_print_anoms(tag, anoms, "%s t=%.0fs elim=%d esc=%d mach=%d resc=%d" % [
		str(st["outcome_code"]), float(st["time"]), int(st["eliminated"]),
		int(st["escaped"]), int(st["machines_done"]), int(st["stats"]["rescues"])
	])
	return _tally(anoms, summary_counts)
