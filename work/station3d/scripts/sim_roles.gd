extends SceneTree
## 首批 2 裁決者（波紋司、三頭犬）vs 3 精做破陣者（活屍、磐岩衛士、騎士＋基礎位）批量模擬測試
## 使用 12 格（4×3）破陣者先選 → 裁決者後選區域選點，快速輸出勝率與關鍵戰局數據

const Roles := preload("res://scripts/roles.gd")

func _initialize() -> void:
	StationRules.ensure_map()
	var squad: Array = ["revenant", "rockwall_guardian", "knight", "base_runner"]
	var seeds: Array = [101, 202, 303, 404, 505]
	for hid in ["wave_warden", "cerberus"]:
		var h_name: String = str(Roles.hunter_info(hid)["name"])
		var h_wins := 0
		var s_wins := 0
		var ties := 0
		var tot_time := 0.0
		var tot_elim := 0
		var tot_esc := 0
		var tot_hits := 0
		var tot_rescues := 0
		for sv in seeds:
			var sc: Array = Roles.bot_pick_survivor_cells(sv)
			var hc: int = Roles.bot_pick_hunter_cell(sc, sv)
			var st := StationRules.create_match({
				"seed": sv,
				"surv_cells": sc,
				"hunter_cell": hc,
				"hunter_role": hid,
				"survivor_roles": squad
			})
			var ctrls := StationBots.create_controllers("normal")
			var ticks := 0
			while st["phase"] == "playing" and ticks < 60 * 600 + 5:
				StationBots.step_match(st, ctrls, 1.0 / 60.0)
				ticks += 1
			if st["result"] == "regulator":
				h_wins += 1
			elif st["result"] == "surveyors":
				s_wins += 1
			else:
				ties += 1
			tot_time += float(st["time"])
			tot_elim += int(st["eliminated"])
			tot_esc += int(st["escaped"])
			tot_hits += int(st["stats"]["hits"])
			tot_rescues += int(st["stats"]["rescues"])
			print("  [%s seed=%d %s] %s | t=%.1fs | M=%d | esc=%d elim=%d | hits=%d chairs=%d rescues=%d | pres=%.0f(T%d)" % [
				h_name, sv, str(st.get("active_basement", "")), str(st.get("outcome_code", "")),
				float(st["time"]), int(st["machines_done"]), int(st["escaped"]), int(st["eliminated"]),
				int(st["stats"]["hits"]), int(st["stats"]["chairs"]), int(st["stats"]["rescues"]),
				float(StationRules.regulator_of(st).get("presence", 0.0)), int(StationRules.regulator_of(st).get("presence_tier", 0))
			])
		var n := float(seeds.size())
		print("=== SUMMARY %s vs [活屍/磐岩衛士/騎士/基礎] (%d 場): 裁決勝=%d 平=%d 破陣勝=%d | 均時=%.1fs 均封=%.2f 均撤=%.2f 均命中=%.1f 均救=%.1f ===\n" % [
			h_name, seeds.size(), h_wins, ties, s_wins, tot_time / n, float(tot_elim) / n, float(tot_esc) / n, float(tot_hits) / n, float(tot_rescues) / n
		])
	quit(0)
