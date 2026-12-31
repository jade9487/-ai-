extends SceneTree
## 精選高燃名局產生器：批量跑 24 場完整 1v4 對局（涵蓋波紋司／三頭犬、NW/SE 地下室、12 格區域選點），
## 依戲劇張力（救援博弈、板暈／二連劍擊、死靈法杖隔空救、開門拉扯、雙邊勝負多樣性）評分挑選 Top 5 精選名局存入 .playtest/replays/！

const ReplayIO = preload("res://scripts/replay_io.gd")
const StationRoles = preload("res://scripts/roles.gd")
const STEP := 1.0 / 60.0

func _init() -> void:
	var candidates: Array = []
	var seeds := [101, 102, 103, 301, 304,
				  201, 202, 203, 401, 404]
	print("[CURATE] 開始模擬 10 場多元完整對局以挑選 Top 5 精選名局...")
	for i in range(seeds.size()):
		var sv: int = seeds[i]
		var h_role: String = "wave_warden" if i < 5 else "cerberus"
		var bside: String = "nw" if (i % 2 == 0) else "se"
		var sc := StationRoles.bot_pick_survivor_cells(sv)
		var hc := StationRoles.bot_pick_hunter_cell(sc, sv)
		var st := StationRules.create_match({
			"seed": sv, "basement": bside,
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

		var stats: Dictionary = st["stats"]
		var evs: Array = st["events"]
		var necro_cnt := 0
		var knight_stun_cnt := 0
		var zone_cnt := 0
		var burst_cnt := 0
		var stomp_cnt := 0
		var self_rev_cnt := 0
		var lunge_hit_cnt := 0
		for ev in evs:
			var k: String = str(ev.get("kind", ""))
			if k == "necro_rescue": necro_cnt += 1
			elif k == "knight_stun": knight_stun_cnt += 1
			elif k == "skill_zone_wave": zone_cnt += 1
			elif k == "burst_detonate": burst_cnt += 1
			elif k == "skill_stomp": stomp_cnt += 1
			elif k == "self_revive": self_rev_cnt += 1
			elif k == "skill_dash_hit": lunge_hit_cnt += 1

		var dur: float = float(st["time"])
		var resc: int = int(stats.get("rescues", 0))
		var md: int = int(st["machines_done"])
		var esc: int = int(st["escaped"])
		var elim: int = int(st["eliminated"])
		var pals: int = int(stats.get("pallets_dropped", 0))
		var stuns: int = int(stats.get("pallet_stuns", 0))
		var vaults: int = int(stats.get("vaults", 0))
		var pbroken: int = int(stats.get("pallets_broken", 0))
		var anoms: int = rep.get_anomalies().size()

		# 精彩度評分：高翻窗板窗拉扯、高救援、高修機進度、開門殘局、角色招牌技發動、合理時長（140~420s）、低異常
		var score: float = 0.0
		score += float(resc) * 14.0
		score += float(md) * 9.0
		score += float(vaults) * 4.5 + float(pbroken) * 4.0
		score += float(lunge_hit_cnt) * 14.0
		score += float(necro_cnt) * 18.0
		score += float(knight_stun_cnt) * 20.0
		score += float(zone_cnt) * 5.0
		score += float(burst_cnt) * 10.0
		score += float(stomp_cnt) * 5.0
		score += float(self_rev_cnt) * 15.0
		score += float(pals) * 3.0 + float(stuns) * 16.0
		if bool(st["gates_powered"]):
			score += 24.0
		if esc == 2 and elim == 2:
			score += 34.0 # 最刺激 2 跑平局拉扯
		elif esc >= 3:
			score += 28.0 # 破陣方翻盤大勝
		elif elim == 4 and md >= 3:
			score += 24.0 # 逆風翻盤四封
		if dur >= 140.0 and dur <= 420.0:
			score += 18.0
		elif dur >= 595.0:
			score -= 35.0
		score -= float(anoms) * 12.0

		var rec := {
			"seed": sv, "h_role": h_role, "bside": bside, "state": st, "rep": rep,
			"score": score, "dur": dur, "resc": resc, "md": md, "esc": esc, "elim": elim,
			"necro": necro_cnt, "kstun": knight_stun_cnt, "zone": zone_cnt, "burst": burst_cnt,
			"stomp": stomp_cnt, "srev": self_rev_cnt, "lunge": lunge_hit_cnt, "vaults": vaults,
			"pals": pals, "stuns": stuns, "anoms": anoms,
			"out": str(st["outcome_code"]), "out_lbl": str(st["outcome_label"])
		}
		candidates.append(rec)
		print("  s=%d %-4s %-2s | %-15s | t=%3.0fs md=%d/5 esc=%d elim=%d resc=%d vlt=%d pal=%d lng=%d anom=%d | score=%.1f" % [
			sv, h_role.substr(0, 4), bside, str(st["outcome_code"]), dur, md, esc, elim, resc, vaults, pals, lunge_hit_cnt, anoms, score
		])

	# 排序並兼顧多樣性挑選 5 場（確保同時含波紋司＆三頭犬、且包含破陣勝／平局／裁決翻盤四封）
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["score"]) > float(b["score"])
	)
	var picked: Array = []
	var picked_seeds: Array = []
	# 先挑各類型最精彩 1 場
	var buckets := [
		func(c: Dictionary) -> bool: return str(c["h_role"]) == "wave_warden" and int(c["esc"]) == 2 and int(c["elim"]) == 2,
		func(c: Dictionary) -> bool: return str(c["h_role"]) == "wave_warden" and int(c["elim"]) >= 3 and int(c["md"]) >= 3,
		func(c: Dictionary) -> bool: return str(c["h_role"]) == "cerberus" and int(c["esc"]) >= 3,
		func(c: Dictionary) -> bool: return str(c["h_role"]) == "cerberus" and int(c["elim"]) >= 3,
		func(c: Dictionary) -> bool: return int(c["esc"]) >= 3 or (int(c["esc"]) == 2 and int(c["elim"]) == 2)
	]
	for pred in buckets:
		for c in candidates:
			if int(c["seed"]) in picked_seeds:
				continue
			if pred.call(c):
				picked.append(c)
				picked_seeds.append(int(c["seed"]))
				break
	for c in candidates:
		if picked.size() >= 5:
			break
		if not (int(c["seed"]) in picked_seeds):
			picked.append(c)
			picked_seeds.append(int(c["seed"]))

	# 清除舊 highlight_*.json / .md 再寫入最新 Top 5
	var base_dir: String = ProjectSettings.globalize_path("res://.playtest/replays")
	DirAccess.make_dir_recursive_absolute(base_dir)
	var dir := DirAccess.open(base_dir)
	if dir != null:
		dir.list_dir_begin()
		var fn := dir.get_next()
		while fn != "":
			if not dir.current_is_dir() and fn.begins_with("highlight_"):
				DirAccess.remove_absolute(base_dir.path_join(fn))
			fn = dir.get_next()
		dir.list_dir_end()

	print("\n=== TOP 5 精選名局已寫入 .playtest/replays/ ===")
	for idx in range(picked.size()):
		var c: Dictionary = picked[idx]
		var h_zh := "波紋司" if str(c["h_role"]) == "wave_warden" else "三頭犬"
		var b_zh := "西北地下室" if str(c["bside"]) == "nw" else "東南地下室"
		var tag_title := "精選 #%d｜%s %s（%d跑%d封・%d救）" % [idx + 1, h_zh, str(c["out_lbl"]), int(c["esc"]), int(c["elim"]), int(c["resc"])]
		var parts: Array[String] = []
		parts.append("%s・時長 %.0fs・修完 %d/5 台" % [b_zh, float(c["dur"]), int(c["md"])])
		if int(c["necro"]) > 0: parts.append("死靈法杖隔空救 %d 次" % int(c["necro"]))
		if int(c["kstun"]) > 0: parts.append("騎士二連劍擊暈斷 %d 次" % int(c["kstun"]))
		if int(c["burst"]) > 0: parts.append("二階爆波 %d 次" % int(c["burst"]))
		if int(c["zone"]) > 0: parts.append("烈波壓機 %d 次" % int(c["zone"]))
		if int(c["srev"]) > 0: parts.append("活屍倒地自癒起立 %d 次" % int(c["srev"]))
		if int(c["stuns"]) > 0: parts.append("板砸震暈 %d 次" % int(c["stuns"]))
		var note := "｜".join(parts)
		var stem := "highlight_%02d_%s_s%d" % [idx + 1, str(c["h_role"]).substr(0, 4), int(c["seed"])]
		var rep_obj = c["rep"]
		var saved: Dictionary = rep_obj.save_match(c["state"], ".playtest/replays", "highlight", stem, {
			"highlight_rank": idx + 1,
			"highlight_score": snappedf(float(c["score"]), 0.1),
			"highlight_title": tag_title,
			"highlight_note": note
		})
		print(" #%d [score=%.1f] %s\n    -> %s\n    -> %s" % [idx + 1, float(c["score"]), tag_title, note, str(saved.get("md_path", ""))])
	quit(0)
