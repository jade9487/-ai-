extends SceneTree
## v0.2.0 規則與 Bot 煙霧測試（無頭執行）

var _pass := 0
var _fail := 0

func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		_pass += 1
		print("[test_v2] PASS ", label)
	else:
		_fail += 1
		print("[test_v2] FAIL ", label, (" (" + detail + ")" if detail != "" else ""))

func _run(st: Dictionary, inputs: Dictionary, sec: float) -> void:
	var n := int(round(sec * 60.0))
	for i in range(n):
		StationRules.step(st, inputs, 1.0 / 60.0)

func _park_others(st: Dictionary, keep_id: String) -> void:
	# 把非受測破陣者移到遠端出生點閒置，避免干擾單元測試
	var spots := [[33.5, 33.5], [47.5, 24.5], [8.5, 27.5], [49.5, 7.5]]
	var k := 0
	for s in StationRules.survivor_list(st):
		if str(s["id"]) == keep_id:
			continue
		s["x"] = float(spots[k % spots.size()][0])
		s["y"] = float(spots[k % spots.size()][1])
		s["action"] = null
		k += 1

func _find_open_run(need: int) -> Vector2i:
	# 找橫向至少 need 格連續可通行地面（'.'）的走廊起點格
	var best := Vector2i(-1, -1)
	var best_len := 0
	for ty in range(2, StationRules.H - 2):
		var run := 0
		for tx in range(1, StationRules.W - 1):
			if StationRules.tile_at(tx, ty) == ".":
				run += 1
				if run > best_len:
					best_len = run
					best = Vector2i(tx - run + 1, ty)
			else:
				run = 0
	if best_len < need:
		return Vector2i(-1, -1)
	return best

func _bfs_dist(sx: int, sy: int, gx: int, gy: int, blocked_x: int = -1, blocked_y: int = -1) -> int:
	var w := StationRules.W
	var h := StationRules.H
	var dist := PackedInt32Array()
	dist.resize(w * h)
	dist.fill(-1)
	var s_idx := sy * w + sx
	var g_idx := gy * w + gx
	dist[s_idx] = 0
	var q: Array[int] = [s_idx]
	var head := 0
	while head < q.size():
		var cur := q[head]
		head += 1
		if cur == g_idx:
			return dist[cur]
		var cx := cur % w
		var cy := cur / w
		for off in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var nx: int = cx + off.x
			var ny: int = cy + off.y
			if nx < 0 or ny < 0 or nx >= w or ny >= h:
				continue
			if nx == blocked_x and ny == blocked_y:
				continue
			var nidx := ny * w + nx
			if dist[nidx] != -1:
				continue
			var c := StationRules.tile_at(nx, ny)
			if c == "." or c == "P":
				dist[nidx] = dist[cur] + 1
				q.append(nidx)
	return -1

func _initialize() -> void:
	StationRules.ensure_map()
	var st := StationRules.create_match({"seed": 42})
	_check("地圖尺寸 56x42", StationRules.W == 56 and StationRules.H == 42 and StationRules.MAP_ROWS.size() == 42)
	_check("物件數量：7 機台 / 2 大門 / 18 椅（14 地面＋4 地下室 VIP）/ 22 板 / 9 窗",
		st["machines"].size() == 7 and st["gates"].size() == 2 and st["chairs"].size() == 18 and st["pallets"].size() == 22 and st["windows"].size() == 9,
		"m=%d g=%d c=%d p=%d w=%d" % [st["machines"].size(), st["gates"].size(), st["chairs"].size(), st["pallets"].size(), st["windows"].size()])
	var has_mist := false
	for r in StationRules.MAP_ROWS:
		if str(r).find("~") >= 0:
			has_mist = true
	_check("已完全移除霧區 (~)", not has_mist)

	# 空間骨架驗證 1：0 浮空板、每塊板嚴格兩側夾牆，且三類分層與繞行長度吻合
	var bad_pallets: Array = []
	var tier_counts := {"safe": 0, "mindgame": 0, "unsafe": 0}
	var tier_mismatch: Array = []
	for pd in StationRules.PALLET_DEFS:
		var px := int(pd["tx"])
		var py := int(pd["ty"])
		var n := StationRules.tile_at(px, py - 1)
		var s := StationRules.tile_at(px, py + 1)
		var w_c := StationRules.tile_at(px - 1, py)
		var e_c := StationRules.tile_at(px + 1, py)
		var clamped_we := StationRules.is_wall_char(w_c) and StationRules.is_wall_char(e_c) and n == "." and s == "."
		var clamped_ns := StationRules.is_wall_char(n) and StationRules.is_wall_char(s) and w_c == "." and e_c == "."
		if not clamped_we and not clamped_ns:
			bad_pallets.append("%s(%d,%d)" % [pd["id"], px, py])
			continue
		var detour := _bfs_dist(px, py - 1, px, py + 1, px, py) if clamped_we else _bfs_dist(px - 1, py, px + 1, py, px, py)
		var tier: String = str(pd["tier"])
		tier_counts[tier] = int(tier_counts.get(tier, 0)) + 1
		if tier == "safe" and detour < 15:
			tier_mismatch.append("%s safe detour=%d" % [pd["id"], detour])
		elif tier == "mindgame" and (detour < 7 or detour > 14):
			tier_mismatch.append("%s mindgame detour=%d" % [pd["id"], detour])
		elif tier == "unsafe" and detour > 6:
			tier_mismatch.append("%s unsafe detour=%d" % [pd["id"], detour])
	_check("所有木板皆嚴格兩側夾牆（0 浮空板）", bad_pallets.is_empty(), str(bad_pallets))
	_check("板子分層配置（共 22 板：3 安全＋博弈／危險）且幾何繞行吻合",
		tier_counts["safe"] == 3 and tier_counts["mindgame"] >= 14 and tier_counts["unsafe"] >= 3 and tier_mismatch.is_empty(),
		"counts=%s mismatch=%s" % [str(tier_counts), str(tier_mismatch)])

	# 空間骨架驗證 2：所有窗戶皆兩側夾牆、兩面可通行 + 全圖 11 窗＋18 板 8 方向斜角翻越零卡牆壓測！
	var bad_windows: Array = []
	for wd in StationRules.WINDOW_DEFS:
		var wx := int(wd["tx"])
		var wy := int(wd["ty"])
		var n := StationRules.tile_at(wx, wy - 1)
		var s := StationRules.tile_at(wx, wy + 1)
		var w_c := StationRules.tile_at(wx - 1, wy)
		var e_c := StationRules.tile_at(wx + 1, wy)
		var ok_w := (StationRules.is_wall_char(w_c) and StationRules.is_wall_char(e_c) and n == "." and s == ".") or (StationRules.is_wall_char(n) and StationRules.is_wall_char(s) and w_c == "." and e_c == ".")
		if not ok_w:
			bad_windows.append("%s(%d,%d)" % [wd["id"], wx, wy])
	_check("所有窗戶皆嚴格夾牆且兩側可通行", bad_windows.is_empty(), str(bad_windows))

	var vault_stuck: Array = []
	var dirs8 := [
		Vector2(0.0, -0.9), Vector2(0.0, 0.9), Vector2(-0.9, 0.0), Vector2(0.9, 0.0),
		Vector2(-0.95, -0.35), Vector2(0.95, -0.35), Vector2(-0.95, 0.35), Vector2(0.95, 0.35),
		Vector2(-0.35, -0.95), Vector2(0.35, -0.95), Vector2(-0.35, 0.95), Vector2(0.35, 0.95)
	]
	for bside in ["nw", "se"]:
		var st_vt := StationRules.create_match({"seed": 99, "basement": bside})
		for pal_v in st_vt["pallets"]:
			pal_v["state"] = "dropped"
		var reg_v := StationRules.regulator_of(st_vt)
		var test_objs: Array = []
		test_objs.append_array(st_vt["windows"])
		test_objs.append_array(st_vt["pallets"])
		for obj in test_objs:
			var ox_v: float = float(obj["x"])
			var oy_v: float = float(obj["y"])
			for off_v in dirs8:
				var ov: Vector2 = off_v
				reg_v["x"] = ox_v + ov.x
				reg_v["y"] = oy_v + ov.y
				var land: Vector2 = StationRules._vault_landing(st_vt, reg_v, obj)
				if not StationRules.can_stand_state(st_vt, land.x, land.y, 0.30):
					vault_stuck.append("%s/%s land_solid (%.2f,%.2f)" % [bside, str(obj["id"]), land.x, land.y])
					continue
				# 確認落地後可朝至少一個方向自由移動不卡死，且能連通到中場 (27,20) 非死胡同！
				var can_walk := false
				for moff in [Vector2(0.18, 0), Vector2(-0.18, 0), Vector2(0, 0.18), Vector2(0, -0.18)]:
					var mv: Vector2 = moff
					if StationRules.can_stand_state(st_vt, land.x + mv.x, land.y + mv.y, 0.30):
						can_walk = true
						break
				var ltx: int = int(floor(land.x))
				var lty: int = int(floor(land.y))
				var to_mid := _bfs_dist(ltx, lty, 27, 20)
				if not can_walk or to_mid >= 9999:
					vault_stuck.append("%s/%s trapped (%.2f,%.2f) bfs=%d" % [bside, str(obj["id"]), land.x, land.y, to_mid])
	# 實機逐拍模擬：全圖 11 座窗 × 兩側斜角逼近（22 組完整 StationRules.step 實戰翻窗）必須真正跨到對側且落地後能自由走離！
	var live_vault_ok := true
	for w_lv in StationRules.WINDOW_DEFS:
		var wx_l: float = float(w_lv["x"])
		var wy_l: float = float(w_lv["y"])
		var is_ns: bool = (str(w_lv["orient"]) == "ns")
		for side_sign in [-1.0, 1.0]:
			var st_lv := StationRules.create_match({"seed": 77, "basement": "nw"})
			var reg_lv := StationRules.regulator_of(st_lv)
			for s_lv in StationRules.survivor_list(st_lv):
				s_lv["x"] = 27.5; s_lv["y"] = 20.5
			# 構造略帶斜角（模擬玩家貼牆斜走按 E）的合法起點
			var sp_x: float = wx_l + (side_sign * 0.92 if is_ns else 0.35)
			var sp_y: float = wy_l + (0.35 if is_ns else side_sign * 0.92)
			if not StationRules.can_stand_state(st_lv, sp_x, sp_y, 0.30):
				sp_x = wx_l + (side_sign * 1.0 if is_ns else 0.0)
				sp_y = wy_l + (0.0 if is_ns else side_sign * 1.0)
			reg_lv["x"] = sp_x; reg_lv["y"] = sp_y
			StationRules.step(st_lv, {"R": {"interact": true}}, 1.0 / 60.0)
			if reg_lv["action"] == null or str(reg_lv["action"]["type"]) != "vault_window":
				live_vault_ok = false
				vault_stuck.append("%s(%.0f) no_start at (%.2f,%.2f)" % [str(w_lv["id"]), side_sign, sp_x, sp_y])
				continue
			for _t in range(110):
				StationRules.step(st_lv, {"R": {}}, 1.0 / 60.0)
			var landed := Vector2(float(reg_lv["x"]), float(reg_lv["y"]))
			var crossed: bool = ((landed.x - wx_l) * side_sign < -0.5) if is_ns else ((landed.y - wy_l) * side_sign < -0.5)
			if reg_lv["action"] != null or not StationRules.can_stand_state(st_lv, landed.x, landed.y, 0.30) or not crossed:
				live_vault_ok = false
				vault_stuck.append("%s(%.0f) bad_land %s->%s" % [str(w_lv["id"]), side_sign, str(Vector2(sp_x, sp_y)), str(landed)])
				continue
			# 確認落地後四向至少有一個方向可連走 45 拍並位移 >= 1.5 格（絕不卡死！）
			var max_moved := 0.0
			for wd_v in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
				var dir_v: Vector2 = wd_v
				reg_lv["x"] = landed.x; reg_lv["y"] = landed.y
				for _t2 in range(45):
					StationRules.step(st_lv, {"R": {"move_x": dir_v.x, "move_y": dir_v.y}}, 1.0 / 60.0)
				max_moved = maxf(max_moved, Vector2(float(reg_lv["x"]), float(reg_lv["y"])).distance_to(landed))
			if max_moved < 0.85:
				live_vault_ok = false
				vault_stuck.append("%s(%.0f) stuck_after_land %s max_mv=%.2f" % [str(w_lv["id"]), side_sign, str(landed), max_moved])
	_check("全圖 11 窗＋18 板 × 12 角度 × 雙地下室（696 組＋22 組全窗雙向實機翻越走離）零卡牆零死角",
		vault_stuck.is_empty() and live_vault_ok, str(vault_stuck.slice(0, 5)))

	# 空間骨架驗證 3：兩座無敵房防連串間隔、防斜線直衝大房、大門脫鉤、機台不置於無敵房內部
	var strong_gap := _bfs_dist(15, 10, 40, 31)
	_check("兩座無敵房之間步行間隔 >= 30 格（防連串）", strong_gap >= 30, "gap=%d" % strong_gap)
	var strong_entries := [Vector2(9.5, 6.5), Vector2(15.5, 10.5), Vector2(10.5, 13.5), Vector2(46.5, 35.5), Vector2(40.5, 31.5), Vector2(45.5, 28.5)]
	var mid_probes := [Vector2(25.5, 16.5), Vector2(27.5, 20.5), Vector2(22.5, 24.5), Vector2(32.5, 22.5), Vector2(19.5, 23.5), Vector2(36.5, 20.5), Vector2(27.5, 10.5), Vector2(27.5, 31.5)]
	var diag_leaks := 0
	for ep in strong_entries:
		for mp_v in mid_probes:
			if StationRules.trace_sight(mp_v.x, mp_v.y, ep.x, ep.y) == StationRules.WALL_NONE:
				diag_leaks += 1
	_check("防斜線直衝大房：薄牆精準視線下中場到兩座大房出入口幾乎零直線空道（<=1）", diag_leaks <= 1, "leaks=%d" % diag_leaks)

	# 深淵地下室驗證：每局僅啟用 NW 或 SE 之一（未啟用側梯口封死、啟用側含 4 座 VIP 尖刺）
	var st_bnw := StationRules.create_match({"seed": 2, "basement": "nw"})
	var st_bse := StationRules.create_match({"seed": 3, "basement": "se"})
	var vip_nw := 0
	for c_nw in st_bnw["chairs"]:
		if bool(c_nw.get("basement", false)) and str(c_nw.get("vault", "")) == "nw":
			vip_nw += 1
	var vip_se := 0
	for c_se in st_bse["chairs"]:
		if bool(c_se.get("basement", false)) and str(c_se.get("vault", "")) == "se":
			vip_se += 1
	_check("深淵地下室單側啟用：NW 啟用時 SE 梯口封死、SE 啟用時 NW 梯口封死且各含 4 座 VIP 尖刺",
		vip_nw == 4 and vip_se == 4
		and not StationRules.is_solid_for(st_bnw, 7, 6) and StationRules.is_solid_for(st_bnw, 48, 35)
		and StationRules.is_solid_for(st_bse, 7, 6) and not StationRules.is_solid_for(st_bse, 48, 35)
		and StationRules.elevation_at(3.5, 2.5) <= -1.99 and StationRules.elevation_at(52.5, 38.5) <= -1.99)
	var gate_ok := true
	for gd in StationRules.GATE_DEFS:
		var gx := float(gd["x"])
		var gy := float(gd["y"])
		var d_nw := Vector2(gx, gy).distance_to(Vector2(11.5, 10.5))
		var d_se := Vector2(gx, gy).distance_to(Vector2(44.5, 31.5))
		if d_nw < 15.0 or d_se < 15.0:
			gate_ok = false
	_check("兩扇逃生門皆與兩座無敵房脫鉤（距離 >= 15 格）", gate_ok)
	var chair_win_too_close: Array = []
	for cd_chk in StationRules.CHAIR_DEFS:
		var cp_v := Vector2(float(cd_chk["x"]), float(cd_chk["y"]))
		for wd_chk in StationRules.WINDOW_DEFS:
			var wz := StationRules.region_of(int(wd_chk["tx"]), int(wd_chk["ty"]))
			if wz == "strong_nw" or wz == "strong_se":
				var dwc := cp_v.distance_to(Vector2(float(wd_chk["x"]), float(wd_chk["y"])))
				if dwc < 6.0:
					chair_win_too_close.append("%s-%s=%.1f" % [str(cd_chk["id"]), str(wd_chk["id"]), dwc])
	_check("所有地面封印尖刺皆遠離兩座無敵房窗戶（>= 6.0 格，避免走一步進無敵窗）", chair_win_too_close.is_empty(), str(chair_win_too_close))
	var m_in_strong := 0
	var m_left := 0
	var m_right := 0
	for md in StationRules.MACHINE_DEFS:
		var rz := StationRules.region_of(int(md["tx"]), int(md["ty"]))
		if rz == "strong_nw" or rz == "strong_se":
			m_in_strong += 1
		if int(md["tx"]) < 26:
			m_left += 1
		elif int(md["tx"]) > 29:
			m_right += 1
	_check("7 台機台皆不在無敵房內部且左右半場均衡（左3 中1 右3）", m_in_strong == 0 and m_left == 3 and m_right == 3, "strong=%d L=%d R=%d" % [m_in_strong, m_left, m_right])

	# 空間骨架驗證 4：4 組出生點方案全部滿足分散、不進無敵房、開局零直線視距
	var spawn_issues: Array = []
	for pi in range(StationRules.SPAWN_PRESETS.size()):
		var pst := StationRules.create_match({"seed": 1, "spawn_preset": pi})
		var h_p := StationRules.regulator_of(pst)
		var h_z := StationRules.region_of(int(floor(float(h_p["x"]))), int(floor(float(h_p["y"]))))
		if h_z == "strong_nw" or h_z == "strong_se":
			spawn_issues.append("P%d hunter in strong" % (pi + 1))
		var seen_z := {}
		for sv in StationRules.survivor_list(pst):
			var sx := float(sv["x"])
			var sy := float(sv["y"])
			var sz := StationRules.region_of(int(floor(sx)), int(floor(sy)))
			if sz == "strong_nw" or sz == "strong_se":
				spawn_issues.append("P%d %s in strong" % [pi + 1, sv["id"]])
			seen_z[sz] = true
			if StationRules.has_clear_los(pst, float(h_p["x"]), float(h_p["y"]), sx, sy):
				spawn_issues.append("P%d clear LOS to %s" % [pi + 1, sv["id"]])
		if seen_z.size() != 4:
			spawn_issues.append("P%d unique zones=%d" % [pi + 1, seen_z.size()])
	_check("4 組出生點皆 4/4 分區分散、不刷無敵房且開局零直線視距", spawn_issues.is_empty(), str(spawn_issues))

	# 三級牆體分級與無多餘雜柱驗證（高牆 '#' / 半高牆 '='，已清除地圖無意義小柱 'o'）
	var stray_bollards := 0
	for r_b in StationRules.MAP_ROWS:
		for ci_b in range(str(r_b).length()):
			if str(r_b)[ci_b] == "o":
				stray_bollards += 1
	_check("三級牆體分級正確(#=3 / ==2 / o=1)且已清空無意義雜柱(o=0)",
		StationRules.wall_tier(21, 16) == StationRules.WALL_HIGH
		and StationRules.wall_tier(28, 15) == StationRules.WALL_HALF
		and StationRules.wall_tier_char("o") == StationRules.WALL_BOLLARD
		and stray_bollards == 0, "o=%d" % stray_bollards)
	_check("高牆 '#' 封死視線與攻擊",
		StationRules.trace_sight(20.5, 16.5, 22.5, 16.5) == StationRules.WALL_HIGH
		and not StationRules.has_los(st, 20.5, 16.5, 22.5, 16.5)
		and not StationRules.has_attack_los(st, 20.5, 16.5, 22.5, 16.5))
	_check("半高牆 '=' 擋直視與攻擊，但允許高視角輪廓穿透",
		StationRules.trace_sight(28.5, 14.2, 28.5, 16.2) == StationRules.WALL_HALF
		and StationRules.has_los(st, 28.5, 14.2, 28.5, 16.2)
		and not StationRules.has_clear_los(st, 28.5, 14.2, 28.5, 16.2)
		and not StationRules.has_attack_los(st, 28.5, 14.2, 28.5, 16.2))
	_check("矮墩 'o' 定義正確且不擋近身揮刀（地圖已清空多餘雜柱）",
		StationRules.wall_tier_char("o") == StationRules.WALL_BOLLARD
		and StationRules.trace_sight(26.5, 22.5, 28.5, 22.5) == StationRules.WALL_NONE)

	# 1 格卡位窄道實戰卡位測試（裁決者堵 NW 東窄門 (15,10) 擋住破陣者，受擊無敵時可穿過防卡死）
	var st_bb := StationRules.create_match({"seed": 19})
	var r_bb := StationRules.regulator_of(st_bb)
	var s_bb := StationRules.get_player(st_bb, "S1")
	r_bb["x"] = 15.5; r_bb["y"] = 10.5
	s_bb["x"] = 14.4; s_bb["y"] = 10.5
	_run(st_bb, {"S1": {"move_x": 1.0, "move_y": 0.0}}, 0.8)
	var blocked_in_choke: bool = float(s_bb["x"]) < 15.1
	s_bb["invuln"] = 1.4
	_run(st_bb, {"S1": {"move_x": 1.0, "move_y": 0.0}}, 1.2)
	var passed_on_invuln: bool = float(s_bb["x"]) > 15.8
	_check("1 格窄道實戰卡位：裁決者站門洞可擋住破陣者，受擊無敵時可穿過防卡死",
		blocked_in_choke and passed_on_invuln,
		"before=%.2f after_ok=%s" % [float(s_bb["x"]), str(passed_on_invuln)])

	# 雙方不對稱視角邊界測試
	var vst := StationRules.create_match({"seed": 3})
	var vreg := StationRules.regulator_of(vst)
	var vs1 := StationRules.get_player(vst, "S1")
	var vs2 := StationRules.get_player(vst, "S2")
	var vs3 := StationRules.get_player(vst, "S3")
	var vs4 := StationRules.get_player(vst, "S4")
	# 1) 隔半高牆 '=' (28,15)：監管看到 silhouette（含向量／狀態、無 facing）、求生僅心跳（無精準座標）
	vreg["x"] = 28.5; vreg["y"] = 13.8
	vs1["x"] = 28.5; vs1["y"] = 16.2
	# 2) 無遮蔽近距 (31.5,13.8)：雙方皆 clear 直視
	vs2["x"] = 31.5; vs2["y"] = 13.8
	# 3) 藏在高牆大房 NW 內 (10.5, 8.5)：監管 hidden，不可見也不進 silhouette
	vs3["x"] = 10.5; vs3["y"] = 8.5
	# 4) 遠距無遮蔽 18 格（超過求生 11+3=14 緩衝）：求生為 none（不給精準位置），監管仍可直視
	vs4["x"] = 46.5; vs4["y"] = 13.8
	var robs := StationRules.observe_for_regulator(vst)
	var sil_ids := []
	var sil_has_facing := false
	for sv in robs["silhouettes"]:
		sil_ids.append(sv["id"])
		if sv.has("facing"):
			sil_has_facing = true
	var vis_ids := []
	for vv in robs["visible"]:
		vis_ids.append(vv["id"])
	_check("監管視角分層：低牆目標進 silhouette（無 facing）、矮墩/直視進 visible、高牆內大房完全隱藏",
		("S1" in sil_ids) and not ("S1" in vis_ids) and not sil_has_facing
		and ("S2" in vis_ids) and ("S4" in vis_ids)
		and not ("S3" in vis_ids) and not ("S3" in sil_ids),
		"vis=%s sil=%s" % [str(vis_ids), str(sil_ids)])
	# 高牆內靜止躲藏不洩漏到宏觀分區群聚
	var nw_leaked := false
	for zc in robs["macro"]["zone_clusters"]:
		if zc["zone"] == "strong_nw":
			nw_leaked = true
	_check("高牆大房內靜止藏匿不洩漏至監管宏觀分區群聚", not nw_leaked, str(robs["macro"]["zone_clusters"]))
	# 求生視角三層：隔半高牆僅心跳（無精準座標/朝向）、緩衝內無遮擋 clear、超 14 格為 none
	var sobs1 := StationRules.observe_for_survivor(vst, "S1")
	var sobs2 := StationRules.observe_for_survivor(vst, "S2")
	var sobs4 := StationRules.observe_for_survivor(vst, "S4")
	_check("求生視角邊界：隔低牆僅心跳無座標、心跳+緩衝內直視精準、超 14 格無精準站位",
		sobs1["regulator"]["tier"] == "heartbeat" and sobs1["regulator"]["x"] == null and sobs1["regulator"]["facing"] == null
		and sobs2["regulator"]["tier"] == "clear" and sobs2["regulator"]["x"] != null and sobs2["regulator"]["facing"] != null
		and sobs4["regulator"]["tier"] == "none" and sobs4["regulator"]["x"] == null,
		"s1=%s s2=%s s4=%s" % [sobs1["regulator"]["tier"], sobs2["regulator"]["tier"], sobs4["regulator"]["tier"]])
	# 監管最後已知殘影：先看見 S3 再躲進高牆 → 留 last_known；超時後消失
	vs3["x"] = 25.5; vs3["y"] = 13.8
	_run(vst, {}, 0.1)
	vs3["x"] = 10.5; vs3["y"] = 8.5
	_run(vst, {}, 0.2)
	var robs_lk := StationRules.observe_for_regulator(vst)
	var has_s3_lk := false
	for lk in robs_lk["last_known"]:
		if lk["id"] == "S3":
			has_s3_lk = true
	_run(vst, {}, 4.2)
	var robs_lk2 := StationRules.observe_for_regulator(vst)
	var still_s3_lk := false
	for lk2 in robs_lk2["last_known"]:
		if lk2["id"] == "S3":
			still_s3_lk = true
	_check("高牆遮蔽區保留最後已知殘影並在 TTL 後過期清除", has_s3_lk and not still_s3_lk)
	# 監管直線除高牆外全圖可見（長距 30+ 格無高牆依然為 clear）
	var vreg_far_x := float(vreg["x"])
	var vreg_far_y := float(vreg["y"])
	vreg["x"] = 18.5; vreg["y"] = 13.5
	vs4["x"] = 50.5; vs4["y"] = 13.5
	var long_tier: String = StationRules.classify_regulator_sight(vst, vreg, vs4)
	_check("監管直線無高牆跨半圖（32 格）依然清晰可見", long_tier == "clear", "tier=%s" % long_tier)
	vreg["x"] = vreg_far_x; vreg["y"] = vreg_far_y
	# 宏觀機台資訊差：僅在「正在修機」時回報相對進度區間與抖動強度；停手沒人修時立即靜止（idle / shake=0）！
	vs3["x"] = 11.5; vs3["y"] = 3.2
	_run(vst, {"S3": {"interact": true}}, 20.0) # ~28.6% -> 正在修：26-50%, shake_level=2
	var robs_m := StationRules.observe_for_regulator(vst)
	var m1_working_ok := false
	var m1_leaks_progress := false
	for am in robs_m["machines"]:
		if am["id"] == "M1":
			m1_working_ok = (str(am["progress_band"]) == "26-50%" and int(am["min_pct"]) == 26 and int(am["max_pct"]) == 50 and int(am["shake_level"]) == 2 and bool(am["active"]))
			if am.has("progress"):
				m1_leaks_progress = true
	_run(vst, {}, 0.1) # 停手沒人修 → 應停止晃動並回報 idle（資訊差）
	var robs_m_idle := StationRules.observe_for_regulator(vst)
	var m1_idle_ok := false
	for am2 in robs_m_idle["machines"]:
		if am2["id"] == "M1":
			m1_idle_ok = (str(am2["progress_band"]) == "idle" and int(am2["shake_level"]) == 0 and not bool(am2["active"]))
	_check("封印石資訊差：修機中回報相對進度與抖動（26-50% / 2）、停手即靜止（idle / 0）且不洩漏小數", m1_working_ok and m1_idle_ok and not m1_leaks_progress)

	# 機台進度保留 + 70s 完成
	var s1 := StationRules.get_player(st, "S1")
	s1["x"] = 11.5
	s1["y"] = 3.2
	_run(st, {"S1": {"interact": true}}, 10.0)
	_check("單人修機 10 秒進度約 10/60", absf(float(st["machines"][0]["progress"]) - 10.0) < 0.25, "p=%.2f" % float(st["machines"][0]["progress"]))
	_run(st, {}, 2.0)
	_check("中斷修機後進度保留", absf(float(st["machines"][0]["progress"]) - 10.0) < 0.25)

	# 攻擊：擦刀 3.5s + 空刀 0.75s + 恐懼震懾
	st = StationRules.create_match({"seed": 7})
	var reg := StationRules.regulator_of(st)
	s1 = StationRules.get_player(st, "S1")
	reg["x"] = 23.5
	reg["y"] = 20.5
	s1["x"] = 25.0
	s1["y"] = 20.5
	_run(st, {"R": {"aim": PI, "attack": true}}, 1.0 / 60.0)
	_check("空刀硬直約 0.75s", absf(float(reg["recovery"]) - 0.75) < 0.05, "rec=%.2f" % float(reg["recovery"]))
	_run(st, {}, 1.0)
	_run(st, {"R": {"aim": 0.0, "attack": true}}, 1.0 / 60.0)
	_check("命中健康求生者 → 受傷 + 擦刀 3.5s", s1["state"] == "injured" and absf(float(reg["recovery"]) - 3.5) < 0.05)

	# 恐懼震懾
	st = StationRules.create_match({"seed": 8})
	reg = StationRules.regulator_of(st)
	s1 = StationRules.get_player(st, "S1")
	reg["x"] = 10.5
	reg["y"] = 3.2
	s1["x"] = 11.5
	s1["y"] = 3.2
	s1["action"] = {"type": "decode", "target_id": "M1", "progress": 5.0, "duration": 70.0}
	_run(st, {"R": {"aim": 0.0, "attack": true}}, 1.0 / 60.0)
	_check("交互中被命中觸發恐懼震懾（直接倒地＋滿血震懾直開一階 1000 威壓）",
		s1["state"] == "downed" and int(st["stats"]["terror_shocks"]) == 1 and int(reg["presence_tier"]) >= 1 and float(reg["presence"]) >= 1000.0,
		"tier=%d pres=%.0f" % [int(reg["presence_tier"]), float(reg["presence"])])

	# 放板砸暈 3.5s + 踩板 2.0s
	st = StationRules.create_match({"seed": 9})
	reg = StationRules.regulator_of(st)
	s1 = StationRules.get_player(st, "S1")
	var pal: Dictionary = st["pallets"][2] # EW-wall P(44,8)
	s1["x"] = float(pal["x"])
	s1["y"] = float(pal["y"]) - 0.9
	reg["x"] = float(pal["x"])
	reg["y"] = float(pal["y"]) + 0.25
	_run(st, {"S1": {"interact": true}}, 1.0 / 60.0)
	_check("木板放倒砸暈調節者 3.5s", pal["state"] == "dropped" and float(reg["stun_t"]) > 3.3, "st=%.2f" % float(reg["stun_t"]))

	# 拘束椅 60s 淘汰與救援
	st = StationRules.create_match({"seed": 10})
	reg = StationRules.regulator_of(st)
	s1 = StationRules.get_player(st, "S1")
	var ch: Dictionary = st["chairs"][0]
	s1["state"] = "downed"
	s1["x"] = float(ch["x"]) - 0.9
	s1["y"] = float(ch["y"])
	reg["x"] = float(ch["x"]) - 0.9
	reg["y"] = float(ch["y"])
	_run(st, {"R": {"interact": true}}, 1.5)
	_check("調節者牽起倒地求生者（含 1.40s 強制牽起動畫）", s1["state"] == "carried" and reg["carrying_id"] == "S1")
	_run(st, {"R": {"interact": true}}, 1.3)
	_check("調節者將求生者掛上拘束椅（含 1.20s 強制掛椅動畫）", s1["state"] == "chaired" and ch["occupant"] == "S1" and int(s1["chair_count"]) == 1)
	_run(st, {}, 30.2)
	_check("一掛滿 30 秒觸發放飛過半線（chair_half_passed）", bool(s1["chair_half_passed"]) and s1["state"] == "chaired")
	_run(st, {}, 30.2)
	_check("掛椅滿 60 秒淘汰", s1["state"] == "eliminated" and int(st["eliminated"]) == 1)

	# 二掛跳至過半線 + 過半後再掛直接秒飛
	var st_ch := StationRules.create_match({"seed": 11})
	var r_ch := StationRules.regulator_of(st_ch)
	var s_ch := StationRules.get_player(st_ch, "S1")
	var s_sav := StationRules.get_player(st_ch, "S2")
	var ch2: Dictionary = st_ch["chairs"][0]
	s_ch["state"] = "downed"; s_ch["x"] = float(ch2["x"]) - 0.9; s_ch["y"] = float(ch2["y"])
	r_ch["x"] = float(ch2["x"]) - 0.9; r_ch["y"] = float(ch2["y"])
	_run(st_ch, {"R": {"interact": true}}, 1.5)
	_run(st_ch, {"R": {"interact": true}}, 1.3) # 一掛
	_run(st_ch, {}, 10.0) # 未過半 (10s)
	s_sav["x"] = float(ch2["x"]) + 0.9; s_sav["y"] = float(ch2["y"])
	_run(st_ch, {"S2": {"interact": true}}, 0.9) # 過半前救下（0.72s 快扯）
	var saved_before_half: bool = (str(s_ch["state"]) == "injured" and not bool(s_ch["chair_half_passed"]))
	# 再次倒地並二掛 → 直接跳至 50% 過半線
	s_ch["state"] = "downed"; s_ch["x"] = float(ch2["x"]) - 0.9; s_ch["y"] = float(ch2["y"])
	r_ch["x"] = float(ch2["x"]) - 0.9; r_ch["y"] = float(ch2["y"])
	_run(st_ch, {"R": {"interact": true}}, 1.5)
	_run(st_ch, {"R": {"interact": true}}, 1.3) # 二掛
	var second_jumps_half: bool = (str(s_ch["state"]) == "chaired" and int(s_ch["chair_count"]) == 2 and bool(s_ch["chair_half_passed"]) and float(s_ch["chair_time"]) >= 29.9)
	# 救下後三掛（已過半再掛）→ 直接淘汰
	_run(st_ch, {"S2": {"interact": true}}, 0.9)
	s_ch["state"] = "downed"; s_ch["x"] = float(ch2["x"]) - 0.9; s_ch["y"] = float(ch2["y"])
	_run(st_ch, {"R": {"interact": true}}, 1.5)
	_run(st_ch, {"R": {"interact": true}}, 1.3)
	_check("放飛階段邏輯：過半前救→二掛跳過半線→過半後再掛秒飛", saved_before_half and second_jumps_half and s_ch["state"] == "eliminated")

	# 四殺（4K）與最後一人上椅無人可救秒飛測試（3 殺不得提前結束！）
	var st4k := StationRules.create_match({"seed": 21})
	var r4k := StationRules.regulator_of(st4k)
	var ch4k: Dictionary = st4k["chairs"][0]
	for idx_k in range(3):
		var sk: Dictionary = StationRules.get_player(st4k, "S%d" % (idx_k + 1))
		sk["state"] = "eliminated"
	st4k["eliminated"] = 3
	_run(st4k, {}, 0.1)
	var still_playing_at_3k: bool = (st4k["phase"] == "playing")
	var s4k := StationRules.get_player(st4k, "S4")
	s4k["state"] = "downed"; s4k["x"] = float(ch4k["x"]) - 0.9; s4k["y"] = float(ch4k["y"])
	r4k["x"] = float(ch4k["x"]) - 0.9; r4k["y"] = float(ch4k["y"])
	_run(st4k, {"R": {"interact": true}}, 1.5) # 牽起 S4
	_run(st4k, {"R": {"interact": true}}, 1.3) # 掛上椅 → 無人可救直接秒飛 → 4K
	_check("四殺判定：3 殺不提前結束、最後 1 人上椅無人可救秒飛並結算 4K",
		still_playing_at_3k and st4k["phase"] == "over" and st4k["result"] == "regulator" and st4k["outcome_code"] == "4k" and int(st4k["eliminated"]) == 4,
		"3k_play=%s phase=%s code=%s elim=%d" % [str(still_playing_at_3k), str(st4k["phase"]), str(st4k.get("outcome_code", "")), int(st4k["eliminated"])])

	# 四跑（4-escape）判定（3 跑不得提前結束，且開啟傳送陣後必須走進「陣眼中央」才算撤離，站在陣外不算！）
	var st4e := StationRules.create_match({"seed": 22})
	st4e["gates_powered"] = true
	st4e["gates"][0]["open"] = true
	for idx_e in range(3):
		var se: Dictionary = StationRules.get_player(st4e, "S%d" % (idx_e + 1))
		se["state"] = "escaped"
	st4e["escaped"] = 3
	_run(st4e, {}, 0.1)
	var still_playing_at_3e: bool = (st4e["phase"] == "playing")
	var s4e := StationRules.get_player(st4e, "S4")
	s4e["x"] = float(st4e["gates"][0]["x"]); s4e["y"] = float(st4e["gates"][0]["y"]) + 1.35
	_run(st4e, {}, 1.0 / 60.0)
	var not_escaped_outside: bool = (str(s4e["state"]) != "escaped" and st4e["phase"] == "playing")
	# 走進陣眼中央（開啟後 G 格可通行，dist <= 0.68 才撤離！）
	s4e["x"] = float(st4e["gates"][0]["x"]); s4e["y"] = float(st4e["gates"][0]["y"])
	_run(st4e, {}, 1.0 / 60.0)
	_check("四跑與走入陣眼判定：3 跑不提前結束、站在陣外不撤離、走入陣眼中央才結算 4_escape",
		still_playing_at_3e and not_escaped_outside and st4e["phase"] == "over" and st4e["result"] == "surveyors" and st4e["outcome_code"] == "4_escape" and int(st4e["escaped"]) == 4)

	# 放板防卡死 + 氣球砸救測試
	var st_pal := StationRules.create_match({"seed": 23})
	var r_pal := StationRules.regulator_of(st_pal)
	var s1_p := StationRules.get_player(st_pal, "S1")
	var s2_p := StationRules.get_player(st_pal, "S2")
	var pal_t: Dictionary = st_pal["pallets"][1] # EW-wall P(43,7)
	s1_p["x"] = float(pal_t["x"]); s1_p["y"] = float(pal_t["y"]) # 正踩在木板上放板
	r_pal["x"] = float(pal_t["x"]); r_pal["y"] = float(pal_t["y"]) + 0.6
	s2_p["state"] = "carried"; s2_p["x"] = r_pal["x"]; s2_p["y"] = r_pal["y"]
	r_pal["carrying_id"] = "S2"
	_run(st_pal, {"S1": {"interact": true}}, 1.0 / 60.0)
	var not_trapped: bool = StationRules.can_stand_state(st_pal, float(s1_p["x"]), float(s1_p["y"]), 0.30) and StationRules.can_stand_state(st_pal, float(r_pal["x"]), float(r_pal["y"]), 0.30)
	var balloon_saved: bool = (r_pal["carrying_id"] == null and str(s2_p["state"]) == "injured" and float(r_pal["stun_t"]) > 3.3)
	_check("放板自動推離防卡死＋監管牽人被砸觸發氣球砸救", not_trapped and balloon_saved, "stand=%s save=%s" % [str(not_trapped), str(balloon_saved)])

	# 治療倒地／受傷隊友＋進度保留＋累計失血不重置
	var st_h := StationRules.create_match({"seed": 24})
	var sh1 := StationRules.get_player(st_h, "S1")
	var sh2 := StationRules.get_player(st_h, "S2")
	sh1["state"] = "downed"; sh1["x"] = 25.5; sh1["y"] = 13.5
	sh2["x"] = 26.5; sh2["y"] = 13.5
	_run(st_h, {}, 10.0) # 失血 10 秒 → bleedout ~230
	var bleed_after_10: float = float(sh1["bleedout"])
	_run(st_h, {"S2": {"interact": true}}, 6.0) # 摸一半中斷
	var kept_prog: float = float(sh1["heal_progress"])
	_run(st_h, {}, 1.0)
	_run(st_h, {"S2": {"interact": true}}, 6.2) # 摸起變受傷
	var revived_to_injured: bool = (str(sh1["state"]) == "injured" and kept_prog > 5.5)
	_run(st_h, {"S2": {"interact": true}}, 12.2) # 治癒回健康
	var healed_to_healthy: bool = (str(sh1["state"]) == "healthy")
	# 再倒地一次應保留先前失血量（不大於 bleed_after_10）
	sh1["state"] = "injured"
	sh1["hp"] = 1.0
	var rh := StationRules.regulator_of(st_h)
	rh["x"] = 24.5; rh["y"] = 13.5
	_run(st_h, {"R": {"aim": 0.0, "attack": true}}, 1.0 / 60.0)
	var bleed_cumulative: bool = (str(sh1["state"]) == "downed" and float(sh1["bleedout"]) <= bleed_after_10 + 0.1)
	_check("治療隊友（進度保留、倒地→傷→健康）與累計失血不重置", revived_to_injured and healed_to_healthy and bleed_cumulative)

	# 佈陣選點 + ReplayIO 自動存檔驗證（寫入暫存目錄後立即清除，不留垃圾）
	var replay_script := load("res://scripts/replay_io.gd") as GDScript
	var rep = replay_script.new()
	var st_rep := StationRules.create_match({"seed": 77, "spawn_preset": 2})
	rep.begin(st_rep, "survivor", "normal", false, 2)
	_run(st_rep, {}, 1.2)
	rep.sample(st_rep)
	var saved_r: Dictionary = rep.save_match(st_rep, ".playtest/tmp_test_replays")
	var json_ok: bool = bool(saved_r.get("ok", false)) and FileAccess.file_exists(str(saved_r["json_path"])) and FileAccess.file_exists(str(saved_r["md_path"]))
	if FileAccess.file_exists(str(saved_r["json_path"])):
		DirAccess.remove_absolute(str(saved_r["json_path"]))
	if FileAccess.file_exists(str(saved_r["md_path"])):
		DirAccess.remove_absolute(str(saved_r["md_path"]))
	_check("佈陣選點指定 P3 並成功匯出回放 JSON 與 .md 戰報", str(st_rep["spawn_preset"]) == "P3" and json_ok)

	# 階段二角色與 12 格區域選點回歸測試（鎖死全部死限制！）
	var roles_scr := load("res://scripts/roles.gd") as GDScript
	# A) 12 格（4×3）求生先選 → 裁決者後選
	var sc12: Array = roles_scr.bot_pick_survivor_cells(42, 4)
	var hc12: int = int(roles_scr.bot_pick_hunter_cell(sc12, 42))
	var st12 := StationRules.create_match({"seed": 42, "surv_cells": sc12, "hunter_cell": hc12, "hunter_role": "wave_warden", "survivor_roles": ["revenant", "rockwall_guardian", "knight", "base_runner"]})
	_check("12 格區域選點：破陣者先選 4 格不重疊、裁決者後選不重疊且合法落點",
		sc12.size() == 4 and not (hc12 in sc12) and str(st12["spawn_preset"]) == "GRID12")

	# B) 波紋司死限制：爆波不疊加(內1.0/外0.5)＋二階烈波回退不低於0且免疫已解封
	var r_ww := StationRules.regulator_of(st12)
	var s_ww1 := StationRules.get_player(st12, "S1")
	var s_ww2 := StationRules.get_player(st12, "S2")
	r_ww["presence"] = 2500.0; r_ww["presence_tier"] = 2; r_ww["qi"] = 3.0; r_ww["qi_max"] = 3.0
	r_ww["x"] = 25.5; r_ww["y"] = 13.5
	s_ww1["x"] = 26.8; s_ww1["y"] = 13.5 # 內圈 (1.3 格 -> 扣 1.0, 絕不疊 1.5!)
	s_ww2["x"] = 29.2; s_ww2["y"] = 13.5 # 外圈 (3.7 格 -> 扣 0.5)
	_run(st12, {"R": {"skill3": true}}, 0.55)
	var burst_ok: bool = absf(float(s_ww1["hp"]) - 1.0) < 0.01 and absf(float(s_ww2["hp"]) - 1.5) < 0.01
	# 二階烈波回退進度（含 0.50s 施法前搖＋0.55s 落地預警博弈窗）
	st12["machines"][0]["progress"] = 10.0
	r_ww["x"] = 11.5; r_ww["y"] = 4.5; r_ww["facing"] = -PI * 0.5; r_ww["recovery"] = 0.0; r_ww["action"] = null
	_run(st12, {"R": {"skill2": true}}, 1.0 / 60.0)
	_run(st12, {}, 4.2)
	var regress_ok: bool = float(st12["machines"][0]["progress"]) < 9.0 and float(st12["machines"][0]["progress"]) >= 0.0
	_check("波紋司：二階爆波內1.0/外0.5嚴禁疊加＋二階烈波成功回退封印石進度", burst_ok and regress_ok,
		"hp1=%.1f hp2=%.1f mp=%.2f" % [float(s_ww1["hp"]), float(s_ww2["hp"]), float(st12["machines"][0]["progress"])])

	# C) 三頭犬死限制：1.5 普攻(750威壓)不秒滿血＋合獵分頭前撲 0.5(250威壓)擊倒必開一階(1000威壓)並即消散
	var st_cb := StationRules.create_match({"seed": 50, "hunter_role": "cerberus", "survivor_roles": ["base_runner", "base_runner", "base_runner", "base_runner"]})
	var r_cb := StationRules.regulator_of(st_cb)
	var s_cb := StationRules.get_player(st_cb, "S1")
	r_cb["x"] = 23.5; r_cb["y"] = 24.5; r_cb["facing"] = 0.0; r_cb["presence"] = 0.0; r_cb["presence_tier"] = 0
	s_cb["x"] = 24.9; s_cb["y"] = 24.5
	_run(st_cb, {"R": {"aim": 0.0, "attack": true}}, 1.0 / 60.0)
	var cb_15_ok: bool = str(s_cb["state"]) == "injured" and absf(float(s_cb["hp"]) - 0.5) < 0.01 and absf(float(r_cb["presence"]) - 750.0) < 1.0
	r_cb["recovery"] = 0.0; s_cb["invuln"] = 0.0; r_cb["presence_tier"] = 1 # 測試一階合獵補 0.5 傷
	_run(st_cb, {"R": {"skill2": true}}, 1.0 / 60.0) # 放分頭
	var head_spawned: bool = st_cb["cerberus_heads"].size() == 1
	_run(st_cb, {"R": {"skill2": true}}, 1.0 / 60.0) # 前撲 0.5 -> 擊倒(累計1000威壓開一階)並消散分頭
	var cb_head_ok: bool = head_spawned and st_cb["cerberus_heads"].is_empty() and str(s_cb["state"]) == "downed" and float(r_cb["presence"]) >= 1000.0
	_check("三頭犬：常態 1.5 刀剩 0.5 血(+750威壓)＋補 0.5 擊倒必達 1000 開一階並消散分頭", cb_15_ok and cb_head_ok)

	# D) 活屍輪椅特性與死限制：存在感減半、受治2x、埋地不可攝縛＆放血歸零即淘汰、無限自癒、不可破壞死靈法杖5s必救
	var st_rv := StationRules.create_match({"seed": 51, "hunter_role": "wave_warden", "survivor_roles": ["revenant", "base_runner", "base_runner", "base_runner"]})
	var r_rv := StationRules.regulator_of(st_rv)
	var s_rv := StationRules.get_player(st_rv, "S1")
	var s_ally := StationRules.get_player(st_rv, "S2")
	r_rv["x"] = 23.5; r_rv["y"] = 20.5; s_rv["x"] = 24.8; s_rv["y"] = 20.5
	_run(st_rv, {"R": {"aim": 0.0, "attack": true}}, 1.0 / 60.0) # 打活屍 1.0 刀 → 威壓只給 250!
	var rv_pres_half: bool = absf(float(r_rv["presence"]) - 250.0) < 1.0
	# 受治翻倍：6.2s 即可從 1.0 治回 2.0
	s_ally["x"] = 25.4; s_ally["y"] = 20.5
	_run(st_rv, {"S2": {"interact": true}}, 6.2)
	var rv_heal_2x: bool = str(s_rv["state"]) == "healthy" and absf(float(s_rv["hp"]) - 2.0) < 0.01
	# 埋地不可攝縛 + 放血歸零必淘汰解耦
	s_rv["state"] = "downed"; s_rv["hp"] = 0.0
	_run(st_rv, {"S1": {"skill1": true}}, 1.0 / 60.0)
	r_rv["recovery"] = 0.0; r_rv["x"] = s_rv["x"]; r_rv["y"] = s_rv["y"]
	_run(st_rv, {"R": {"interact": true}}, 1.0 / 60.0) # 嘗試攝縛埋地活屍 → 必須失敗!
	var rv_burrow_block: bool = bool(s_rv["burrowed"]) and r_rv["carrying_id"] == null
	# 提前鑽出 + 無限自癒（20.2s 自己爬起來）
	_run(st_rv, {"S1": {"skill1": true}}, 1.0 / 60.0)
	_run(st_rv, {}, 20.2)
	var rv_self_rev: bool = str(s_rv["state"]) == "injured" and int(s_rv["self_revive_stacks"]) == 1
	# 不可破壞死靈法杖：必須走到封印尖刺附近（<= 3.8 格）才能插下，最多 2 次，5s 必救！
	var ch_rv: Dictionary = st_rv["chairs"][5] # C6(24,21)
	s_ally["state"] = "chaired"; s_ally["chair_id"] = ch_rv["id"]; ch_rv["occupant"] = "S2"
	s_rv["x"] = float(ch_rv["x"]) - 6.0; s_rv["y"] = float(ch_rv["y"]) # 太遠（6 格）不得插杖！
	_run(st_rv, {"S1": {"skill2": true}}, 1.0 / 60.0)
	var far_blocked: bool = st_rv["necro_staffs"].is_empty() and int(s_rv["staff_charges"]) == 2
	s_rv["x"] = float(ch_rv["x"]) - 2.6; s_rv["y"] = float(ch_rv["y"]) # 走到尖刺旁（2.6 格）插下法杖！
	_run(st_rv, {"S1": {"skill2": true}}, 1.0 / 60.0)
	_run(st_rv, {}, 6.1) # 0.85s 讀條 + 5.0s 倒數 → 100% 自動救下 S2!
	var rv_staff_ok: bool = far_blocked and int(s_rv["staff_charges"]) == 1 and str(s_ally["state"]) == "injured" and ch_rv["occupant"] == null
	_check("活屍：存在感減半＋受治2x＋埋地不可攝縛＋倒地無限自癒＋死靈法杖須近椅(<=3.8格)最多2次且5s必救",
		rv_pres_half and rv_heal_2x and rv_burrow_block and rv_self_rev and rv_staff_ok,
		"pres=%s heal2x=%s burrow=%s selfrev=%s staff=%s" % [str(rv_pres_half), str(rv_heal_2x), str(rv_burrow_block), str(rv_self_rev), str(rv_staff_ok)])

	# E) 磐岩衛士與騎士死限制：土堡禁建尖刺旁、踐踏擊退；騎士盾檔0.5+加速擦刀40%、二連劍擊暈斷攝縛+8s免暈
	var st_rk := StationRules.create_match({"seed": 52, "hunter_role": "wave_warden", "survivor_roles": ["rockwall_guardian", "knight", "base_runner", "base_runner"]})
	var r_rk := StationRules.regulator_of(st_rk)
	var s_rw := StationRules.get_player(st_rk, "S1")
	var s_kn := StationRules.get_player(st_rk, "S2")
	var s_b3 := StationRules.get_player(st_rk, "S3")
	# 磐岩衛士土堡禁建於封印尖刺 3.5 格內
	var c0_rk: Dictionary = st_rk["chairs"][0]
	s_rw["x"] = float(c0_rk["x"]) + 1.0; s_rw["y"] = float(c0_rk["y"])
	_run(st_rk, {"S1": {"skill2": true}}, 1.0 / 60.0)
	var bastion_banned_ok: bool = st_rk["bastions"].is_empty()
	# 騎士舉盾扛刀：扣 0.5 血且裁決者收勢加速 40% (3.5 * 0.6 = 2.1s)
	r_rk["x"] = 23.5; r_rk["y"] = 20.5; s_kn["x"] = 24.8; s_kn["y"] = 20.5
	_run(st_rk, {"S2": {"skill1": true}}, 1.0 / 60.0)
	_run(st_rk, {"R": {"aim": 0.0, "attack": true}}, 1.0 / 60.0)
	var kn_shield_ok: bool = absf(float(s_kn["hp"]) - 1.5) < 0.01 and absf(float(r_rk["recovery"]) - 2.1) < 0.1
	# 騎士二連劍擊震暈並救下攝縛中隊友 + 8s 免暈期（背身條件：裁決者背對騎士）
	r_rk["recovery"] = 0.0; r_rk["facing"] = PI; r_rk["carrying_id"] = "S3"; s_b3["state"] = "carried"; s_b3["x"] = r_rk["x"]; s_b3["y"] = r_rk["y"]
	s_kn["stamina"] = 3.0; s_kn["slash_cd"] = 0.0
	_run(st_rk, {"S2": {"skill2": true}}, 1.0 / 60.0)
	s_kn["slash_cd"] = 0.0
	_run(st_rk, {"S2": {"skill2": true}}, 1.0 / 60.0)
	var kn_stun_ok: bool = float(r_rk["stun_t"]) > 2.4 and r_rk["carrying_id"] == null and str(s_b3["state"]) == "injured" and float(r_rk["knight_stun_immune_t"]) > 7.5
	_check("磐岩衛士與騎士：土堡禁建尖刺旁＋盾檔0.5加速收勢40%＋二連劍擊暈斷攝縛與8s免暈",
		bastion_banned_ok and kn_shield_ok and kn_stun_ok,
		"ban=%s sh=%s stun=%s" % [str(bastion_banned_ok), str(kn_shield_ok), str(kn_stun_ok)])

	# E2) 防穿牆擊退與薄牆視線 1:1 對齊回歸測試
	# 1) 磐岩衛士踐踏把貼在高牆 (21, 16) 東側的裁決者往西推 3.2 格 → 必須停在牆東側 (x > 21.5)，絕不可穿牆到西側！
	r_rk["x"] = 22.1; r_rk["y"] = 16.5; r_rk["recovery"] = 0.0; r_rk["stun_t"] = 0.0; r_rk["carrying_id"] = null
	s_rw["x"] = 23.2; s_rw["y"] = 16.5; s_rw["stomp_charges"] = 2.0; s_rw["stomp_min_cd"] = 0.0
	_run(st_rk, {"S1": {"skill1": true}}, 1.0 / 60.0)
	var no_kb_through_wall: bool = float(r_rk["x"]) > 21.55 and StationRules.can_stand_state(st_rk, float(r_rk["x"]), float(r_rk["y"]), 0.30)
	# 2) 薄牆視線對齊：從 (21.85, 16.2) 看向 (21.85, 19.2)（緊貼高牆 (21,16..19) 東側空隙，在該格內但不在薄牆實體上）必須完全無遮蔽！
	var slim_los_ok: bool = StationRules.trace_sight(21.85, 16.2, 21.85, 19.2) == StationRules.WALL_NONE
	_check("防穿牆擊退（踐踏／烈波絕不穿牆到另一面）＋薄牆視線與 3D 實體 1:1 對齊",
		no_kb_through_wall and slim_los_ok,
		"rx=%.2f slim_los=%s" % [float(r_rk["x"]), str(slim_los_ok)])

	# E3) 嚴禁隔板牽人／隔牆牽人／隔板揮刀／隔牆治療／超距交互 全套邊界回歸測試！
	var st_ix := StationRules.create_match({"seed": 66})
	var r_ix := StationRules.regulator_of(st_ix)
	var s_ix1 := StationRules.get_player(st_ix, "S1")
	var s_ix2 := StationRules.get_player(st_ix, "S2")
	var pal_ix: Dictionary = st_ix["pallets"][1] # EW-wall pallet
	pal_ix["state"] = "dropped"
	# (a) 隔已放倒封鎖板牽人（僅距 1.2 格）：必須失敗！
	r_ix["x"] = float(pal_ix["x"]); r_ix["y"] = float(pal_ix["y"]) - 0.62
	s_ix1["state"] = "downed"; s_ix1["x"] = float(pal_ix["x"]); s_ix1["y"] = float(pal_ix["y"]) + 0.62
	_run(st_ix, {"R": {"interact": true}}, 1.0 / 60.0)
	var no_pickup_thru_pal: bool = (r_ix["carrying_id"] == null and str(s_ix1["state"]) == "downed")
	# (b) 隔已放倒封鎖板普攻站立破陣者：必須揮空！
	r_ix["action"] = null; r_ix["recovery"] = 0.0
	s_ix2["state"] = "healthy"; s_ix2["hp"] = 2.0; s_ix2["x"] = float(pal_ix["x"]); s_ix2["y"] = float(pal_ix["y"]) + 0.62
	_run(st_ix, {"R": {"aim": PI * 0.5, "attack": true}}, 1.0 / 60.0)
	var no_hit_thru_pal: bool = (str(s_ix2["state"]) == "healthy" and absf(float(s_ix2["hp"]) - 2.0) < 0.01)
	# (c) 隔高牆 (21, 16) 牽人與治療：必須雙雙失敗！
	r_ix["action"] = null; r_ix["recovery"] = 0.0; r_ix["x"] = 20.9; r_ix["y"] = 16.5
	s_ix1["state"] = "downed"; s_ix1["x"] = 22.0; s_ix1["y"] = 16.5
	s_ix2["x"] = 20.9; s_ix2["y"] = 16.5
	_run(st_ix, {"R": {"interact": true}, "S2": {"interact": true}}, 1.0 / 60.0)
	var no_thru_wall_ix: bool = (r_ix["carrying_id"] == null and float(s_ix1["heal_progress"]) < 0.001)
	# (d) 距離精準邊界：1.60 格牽不到、0.95 格（經 1.40s 牽起動畫）可牽；2.0 格砍不到、1.40 格可砍！
	r_ix["action"] = null; r_ix["x"] = 24.5; r_ix["y"] = 13.5; r_ix["recovery"] = 0.0
	s_ix1["x"] = 26.1; s_ix1["y"] = 13.5 # dist = 1.60 > 1.05
	_run(st_ix, {"R": {"interact": true}}, 1.5)
	var far_pickup_blocked: bool = (r_ix["carrying_id"] == null)
	s_ix1["x"] = 25.45; s_ix1["y"] = 13.5 # dist = 0.95 <= 1.05
	_run(st_ix, {"R": {"interact": true}}, 1.5)
	var close_pickup_ok: bool = (r_ix["carrying_id"] == "S1")
	r_ix["carrying_id"] = null; r_ix["recovery"] = 0.0
	s_ix2["x"] = 26.5; s_ix2["y"] = 13.5 # dist = 2.0 > 1.75
	_run(st_ix, {"R": {"aim": 0.0, "attack": true}}, 1.0 / 60.0)
	var far_atk_blocked: bool = (str(s_ix2["state"]) == "healthy")
	r_ix["recovery"] = 0.0
	s_ix2["x"] = 25.9; s_ix2["y"] = 13.5 # dist = 1.40 <= 1.75
	_run(st_ix, {"R": {"aim": 0.0, "attack": true}}, 1.0 / 60.0)
	var close_atk_ok: bool = (str(s_ix2["state"]) == "injured")
	_check("互動與距離防穿模全套驗證：嚴禁隔板牽人／隔板普攻／隔牆牽人治療＋牽人(1.05/1.40s)與普攻(1.75)精準距離邊界",
		no_pickup_thru_pal and no_hit_thru_pal and no_thru_wall_ix and far_pickup_blocked and close_pickup_ok and far_atk_blocked and close_atk_ok,
		"npal=%s nhit=%s nwall=%s fpk=%s cpk=%s fatk=%s catk=%s" % [str(no_pickup_thru_pal), str(no_hit_thru_pal), str(no_thru_wall_ix), str(far_pickup_blocked), str(close_pickup_ok), str(far_atk_blocked), str(close_atk_ok)])

	# F) 防禦性回歸測試：波紋司技能與普攻完全隔開（0.20s 施法前搖不可移動取消、波動命中給破陣者受擊加速但波紋司不吃擦刀後搖）、Lv.3 vs Lv.5、廣角指定 M6
	var st_wv := StationRules.create_match({"seed": 60, "hunter_role": "wave_warden", "survivor_roles": ["rockwall_guardian", "base_runner", "base_runner", "base_runner"]})
	var r_wv := StationRules.regulator_of(st_wv)
	var s_wv := StationRules.get_player(st_wv, "S2")
	var s_bast := StationRules.get_player(st_wv, "S1")
	r_wv["x"] = 20.5; r_wv["y"] = 13.5; r_wv["facing"] = 0.0; r_wv["qi"] = 2.0
	s_wv["x"] = 24.0; s_wv["y"] = 13.5
	_run(st_wv, {"R": {"aim": 0.0, "skill1": true, "move_x": 1.0}}, 1.0 / 60.0)
	var has_windup: bool = (r_wv["action"] != null and str(r_wv["action"]["type"]) == "cast_wave" and st_wv["projectiles"].is_empty())
	# 前搖期間死按移動鍵：絕不可移動也不取消前搖！
	_run(st_wv, {"R": {"move_x": 1.0, "move_y": 0.0}}, 0.14)
	var no_move_windup: bool = absf(float(r_wv["x"]) - 20.5) < 0.01
	_run(st_wv, {"R": {"move_x": 1.0}}, 0.10) # 前搖結束釋放 Lv.3 波動
	var lv3_ok: bool = (not st_wv["projectiles"].is_empty() and int(st_wv["projectiles"][0]["level"]) == 3 and float(st_wv["projectiles"][0]["dist_left"]) <= 4.3 and float(st_wv["projectiles"][0]["hit_r"]) <= 0.42)
	_run(st_wv, {}, 0.35) # 波動命中 S2 → S2 獲得受擊加速、波紋司不吃擦刀後搖（recovery <= 0.25）！
	var wave_hit_rec_ok: bool = (absf(float(s_wv["hp"]) - 1.0) < 0.01 and float(s_wv["boost"]) > 0.5 and float(r_wv["recovery"]) <= 0.26)
	# 升級至二階測試 Lv.5 波動：射程收短至 7.0 格、命中 1 人即停不貫穿、遇高牆 '#' 截停！
	r_wv["presence"] = 2500.0; r_wv["presence_tier"] = 2; r_wv["qi"] = 3.0; r_wv["qi_max"] = 3.0; r_wv["recovery"] = 0.0; r_wv["wave_cd"] = 0.0
	var s_wv3 := StationRules.get_player(st_wv, "S3")
	var s_wv4 := StationRules.get_player(st_wv, "S4")
	s_wv["x"] = 5.0; s_wv["y"] = 25.0 # 移開 S2
	s_wv3["x"] = 23.0; s_wv3["y"] = 13.5; s_wv3["hp"] = 2.0; s_wv3["state"] = "healthy"
	s_wv4["x"] = 25.0; s_wv4["y"] = 13.5; s_wv4["hp"] = 2.0; s_wv4["state"] = "healthy" # 排在 S3 正後方，不應被貫穿！
	_run(st_wv, {"R": {"aim": 0.0, "skill1": true}}, 1.0 / 60.0)
	_run(st_wv, {}, 0.22)
	var lv5_ok: bool = (not st_wv["projectiles"].is_empty() and int(st_wv["projectiles"][0]["level"]) == 5 and float(st_wv["projectiles"][0]["dist_left"]) >= 6.4 and float(st_wv["projectiles"][0]["dist_left"]) <= 7.2)
	_run(st_wv, {}, 0.45)
	var no_pierce_ok: bool = absf(float(s_wv3["hp"]) - 1.0) < 0.01 and absf(float(s_wv4["hp"]) - 2.0) < 0.01 and st_wv["projectiles"].is_empty()
	# 遇高牆 '#' (21, 16) 必須立即截停，絕不穿牆傷到牆後目標！
	r_wv["x"] = 19.5; r_wv["y"] = 16.5; r_wv["recovery"] = 0.0; r_wv["wave_cd"] = 0.0; r_wv["qi"] = 3.0; r_wv["action"] = null
	s_wv4["x"] = 22.8; s_wv4["y"] = 16.5; s_wv4["hp"] = 2.0; s_wv4["state"] = "healthy"
	_run(st_wv, {"R": {"aim": 0.0, "skill1": true}}, 1.0 / 60.0)
	_run(st_wv, {}, 0.60)
	var high_wall_stop_ok: bool = absf(float(s_wv4["hp"]) - 2.0) < 0.01 and st_wv["projectiles"].is_empty()
	# 烈波僅鎖定封印石（比照傳送）＋縮小半徑 2.05 格＋0.55s 預警後回退進度！
	r_wv["recovery"] = 0.0; r_wv["zone_wave_cd"] = 0.0; r_wv["action"] = null
	_run(st_wv, {"R": {"skill2": true, "skill2_target_id": "M6"}}, 1.0 / 60.0)
	_run(st_wv, {}, 0.56)
	var wide_target_ok: bool = (st_wv["zone_waves"].size() == 1 and str(st_wv["zone_waves"][0]["target_id"]) == "M6" and absf(float(st_wv["zone_waves"][0]["radius"]) - 2.05) < 0.05 and float(st_wv["zone_waves"][0].get("telegraph", 0.0)) > 0.35)
	r_wv["recovery"] = 0.0; r_wv["zone_wave_cd"] = 0.0; r_wv["action"] = null; st_wv["zone_waves"].clear()
	st_wv["machines"][0]["progress"] = 15.0
	_run(st_wv, {"R": {"skill2": true, "skill2_target_id": str(st_wv["machines"][0]["id"])}}, 1.0 / 60.0)
	_run(st_wv, {}, 0.56)
	var lock_tele_ok: bool = (st_wv["zone_waves"].size() == 1 and absf(float(st_wv["machines"][0]["progress"]) - 15.0) < 0.01)
	_run(st_wv, {}, 1.2)
	var lock_reg_ok: bool = float(st_wv["machines"][0]["progress"]) < 14.9
	_check("波紋司 Lv.3/Lv.5(7格・撞高牆即停・不貫穿多目標)＋烈波限鎖機台(2.05格小圈・0.55s預警回退)",
		has_windup and no_move_windup and lv3_ok and wave_hit_rec_ok and lv5_ok and no_pierce_ok and high_wall_stop_ok and wide_target_ok and lock_tele_ok and lock_reg_ok,
		"wu=%s nomv=%s lv3=%s hrec=%s lv5=%s np=%s hw=%s wide=%s ltele=%s lreg=%s" % [str(has_windup), str(no_move_windup), str(lv3_ok), str(wave_hit_rec_ok), str(lv5_ok), str(no_pierce_ok), str(high_wall_stop_ok), str(wide_target_ok), str(lock_tele_ok), str(lock_reg_ok)])

	# H) 磐岩衛士土堡高台免疫地面爆波與普攻驗證
	st_wv["projectiles"].clear()
	r_wv["x"] = 25.5; r_wv["y"] = 13.5; r_wv["recovery"] = 0.0; r_wv["action"] = null; r_wv["burst_cd"] = 0.0; r_wv["qi"] = 3.0
	s_bast["x"] = 26.8; s_bast["y"] = 13.5; s_bast["hp"] = 2.0; s_bast["state"] = "healthy"
	_run(st_wv, {"S1": {"skill2": true}}, 1.0 / 60.0) # 升起土堡
	_run(st_wv, {"R": {"aim": 0.0, "attack": true}}, 1.0 / 60.0) # 普攻應被土堡格擋
	r_wv["recovery"] = 0.0
	_run(st_wv, {"R": {"skill3": true}}, 0.55) # 貼臉爆波應被土堡高台格擋！
	_check("磐岩衛士土堡高台格擋普攻與貼臉地面爆波（零扣血）",
		bool(s_bast["on_bastion"]) and absf(float(s_bast["hp"]) - 2.0) < 0.01,
		"on_b=%s hp=%.1f" % [str(s_bast["on_bastion"]), float(s_bast["hp"])])

	# G) 防禦性回歸測試：活屍 Bot 必須敢頂著裁決者貼臉守屍強行救下尖刺上的隊友！
	var st_camp := StationRules.create_match({"seed": 61, "hunter_role": "wave_warden", "survivor_roles": ["revenant", "base_runner", "base_runner", "base_runner"]})
	var r_cp := StationRules.regulator_of(st_camp)
	var s_rev_b := StationRules.get_player(st_camp, "S1") # 活屍 Bot
	var s_vic := StationRules.get_player(st_camp, "S2")
	var ch_cp: Dictionary = st_camp["chairs"][5] # C6(24,21)
	s_vic["state"] = "chaired"; s_vic["chair_id"] = ch_cp["id"]; ch_cp["occupant"] = "S2"
	s_vic["x"] = ch_cp["x"]; s_vic["y"] = ch_cp["y"]
	# 裁決者直接貼臉守屍 (距離 1.5 格)，活屍在 10 格外起跑
	r_cp["x"] = float(ch_cp["x"]) + 1.2; r_cp["y"] = float(ch_cp["y"]) + 1.0
	s_rev_b["x"] = 24.5; s_rev_b["y"] = 13.5
	var c_cp := StationBots.create_controllers("normal")
	for _t_cp in range(60 * 28):
		if str(s_vic["state"]) != "chaired":
			break
		var h_camp_in := {"aim": atan2(float(s_rev_b["y"]) - float(r_cp["y"]), float(s_rev_b["x"]) - float(r_cp["x"])), "attack": Vector2(float(r_cp["x"]), float(r_cp["y"])).distance_to(Vector2(float(s_rev_b["x"]), float(s_rev_b["y"]))) <= 2.0}
		var s_in_cp := StationBots.step_survivor(st_camp, s_rev_b, c_cp["S1"])
		StationRules.step(st_camp, {"R": h_camp_in, "S1": s_in_cp}, 1.0 / 60.0)
	_check("活屍 Bot 頂著裁決者貼臉守屍依然敢上前並成功救下隊友（不臨陣脫逃）",
		str(s_vic["state"]) == "injured" and int(st_camp["stats"]["rescues"]) >= 1,
		"vic=%s rescues=%d staffs=%d" % [str(s_vic["state"]), int(st_camp["stats"]["rescues"]), st_camp["necro_staffs"].size()])

	# I) 三頭犬（平衡調整版）：凝視自動充能加長（2.15s／二階 1.35s）＋貼牆滑模飛掠小後搖(0.85s)＋一階小圈分頭(1.45格)踏入自動咬 0.5
	var st_cg := StationRules.create_match({"seed": 62, "hunter_role": "cerberus", "survivor_roles": ["base_runner", "base_runner", "base_runner", "base_runner"]})
	var r_cg := StationRules.regulator_of(st_cg)
	var s_cg := StationRules.get_player(st_cg, "S1")
	for other_c in StationRules.survivor_list(st_cg):
		other_c["x"] = 48.5; other_c["y"] = 10.5
	# 把三頭犬放在 y=13.5 貼近南牆 y=15 的走廊，面向東邊 (0.0) 凝視 7.0 格外的 S1
	r_cg["x"] = 18.5; r_cg["y"] = 13.5; r_cg["facing"] = 0.0
	s_cg["x"] = 25.5; s_cg["y"] = 13.5
	_run(st_cg, {"R": {"aim": 0.0}}, 1.50) # 1.50s 時應尚未滿 2.15s！
	var gaze_not_early: bool = float(r_cg.get("mark_progress", 0.0)) < 2.10
	_run(st_cg, {"R": {"aim": 0.0}}, 0.75) # 累計 2.25s 必滿 2.15s！
	var gaze_auto_ok: bool = gaze_not_early and (str(r_cg.get("mark_target", "")) == "S1" and float(r_cg.get("mark_progress", 0.0)) >= 2.14)
	# 觸發零階貼牆斜角滑模突進（驗證沿牆滑模前進 >= 3.4 格而不卡死！）
	var sx0: float = float(r_cg["x"])
	r_cg["y"] = 14.3
	s_cg["y"] = 14.6
	_run(st_cg, {"R": {"skill1": true}}, 1.0 / 60.0)
	var lunge_started: bool = (r_cg["action"] != null and str(r_cg["action"]["type"]) == "cerberus_lunge")
	_run(st_cg, {}, 0.35)
	var d_t0: float = float(r_cg["x"]) - sx0
	var t0_slide_ok: bool = lunge_started and d_t0 >= 3.4 and d_t0 <= 4.7 and StationRules.can_stand_state(st_cg, float(r_cg["x"]), float(r_cg["y"]), 0.30)
	# 二階 5.6 格滑模飛掠＋命中 S1 扣 0.5 血＋小後搖 0.85s（無受擊加速）
	r_cg["presence"] = 2500.0; r_cg["presence_tier"] = 2; r_cg["dash_cd"] = 0.0; r_cg["recovery"] = 0.0; r_cg["action"] = null
	r_cg["x"] = 20.5; r_cg["y"] = 13.5; r_cg["facing"] = 0.0
	s_cg["x"] = 26.6; s_cg["y"] = 13.5; s_cg["hp"] = 2.0; s_cg["state"] = "healthy"
	_run(st_cg, {"R": {"aim": 0.0}}, 1.45) # 二階需 1.35s 滿充能！
	var gaze_t2_fast: bool = float(r_cg.get("mark_progress", 0.0)) >= 1.34
	var sx2: float = float(r_cg["x"])
	_run(st_cg, {"R": {"skill1": true}}, 1.0 / 60.0)
	_run(st_cg, {}, 0.30)
	var d_t2: float = float(r_cg["x"]) - sx2
	var t2_hit_ok: bool = gaze_t2_fast and d_t2 >= 4.7 and absf(float(s_cg["hp"]) - 1.5) < 0.01 and float(s_cg["boost"]) <= 0.01 and float(r_cg["recovery"]) >= 2.80 and float(r_cg["recovery"]) <= 3.30
	# 一階合獵小圈(0.72格)：破陣者踏入封板圈內自動咬 0.5 並消散！
	r_cg["recovery"] = 0.0; r_cg["head_cd"] = 0.0; r_cg["x"] = 20.5; r_cg["y"] = 13.5; r_cg["facing"] = 0.0
	s_cg["x"] = 24.2; s_cg["y"] = 13.5; s_cg["hp"] = 2.0; s_cg["state"] = "healthy"; s_cg["invuln"] = 0.0
	_run(st_cg, {"R": {"skill2": true}}, 1.0 / 60.0) # 放分頭在 (23.7, 13.5)，S1 距 0.5 <= 0.72 立即自動吃 0.5！
	var head_auto_ok: bool = st_cg["cerberus_heads"].is_empty() and absf(float(s_cg["hp"]) - 1.5) < 0.01
	_check("三頭犬平衡驗證：凝視加長(2.15s/1.35s)＋滑模飛掠完整擦刀(3.25s無受擊加速)＋小圈合獵(0.72格)踏入自動咬0.5",
		gaze_auto_ok and t0_slide_ok and t2_hit_ok and head_auto_ok,
		"gaze=%s t0=%.2f slide=%s t2fast=%s d2=%.2f hp=%.1f rec=%.2f hauto=%s" % [str(gaze_auto_ok), d_t0, str(t0_slide_ok), str(gaze_t2_fast), d_t2, float(s_cg["hp"]), float(r_cg["recovery"]), str(head_auto_ok)])

	# J) 風羽行者：旋風突進 4.5 格／0.33s 全程無敵穿過裁決者、固定 3 層不再生、4.5s 段間 CD、0.15s 落地收勢、遇牆／倒板安全停於牆前
	var st_g := StationRules.create_match({"seed": 70, "hunter_role": "wave_warden", "survivor_roles": ["gale_feather", "base_runner", "base_runner", "base_runner"]})
	_park_others(st_g, "S1")
	var gr := StationRules.regulator_of(st_g)
	var gs := StationRules.get_player(st_g, "S1")
	gr["x"] = 21.3; gr["y"] = 13.5; gr["facing"] = 0.0; gr["recovery"] = 0.0; gr["stun_t"] = 0.0; gr["action"] = null
	gs["x"] = 18.5; gs["y"] = 13.5; gs["facing"] = 0.0; gs["hp"] = 2.0; gs["state"] = "healthy"
	var g_init_ok: bool = int(gs["gale_charges"]) == 3 and str(gs["char_id"]) == "gale_feather"
	StationRules.step(st_g, {"S1": {"move_x": 1.0, "move_y": 0.0, "skill1": true}}, 1.0 / 60.0)
	var g_dash_started: bool = float(gs["gale_dash_t"]) > 0.28 and int(gs["gale_charges"]) == 2
	# 突進中技能傷害（波動／爆波等共用 apply_damage 入口）必須免疫
	var g_wave_res: Dictionary = StationRoles.apply_damage(st_g, gr, gs, 1.0, "wave_projectile", {"allow_terror_shock": false})
	var g_wave_immune: bool = not bool(g_wave_res["hit"]) and absf(float(gs["hp"]) - 2.0) < 0.001
	# 突進中裁決者每拍貼臉普攻（含穿過身體瞬間）全部揮空
	var g_attacks := 0
	var g_min_d := 99.0
	var g_guard := 0
	while float(gs["gale_dash_t"]) > 0.0 and g_guard < 60:
		g_guard += 1
		gr["recovery"] = 0.0
		gr["stun_t"] = 0.0
		gr["action"] = null
		var g_ang: float = atan2(float(gs["y"]) - float(gr["y"]), float(gs["x"]) - float(gr["x"]))
		var g_atk0: int = int(st_g["stats"]["attacks"])
		StationRules.step(st_g, {"R": {"aim": g_ang, "attack": true}, "S1": {"move_x": 1.0, "move_y": 0.0}}, 1.0 / 60.0)
		if int(st_g["stats"]["attacks"]) > g_atk0:
			g_attacks += 1
		g_min_d = minf(g_min_d, StationRules._dist(float(gr["x"]), float(gr["y"]), float(gs["x"]), float(gs["y"])))
	var g_end_x: float = float(gs["x"])
	var g_dash_ok: bool = g_init_ok and g_dash_started and g_wave_immune and int(gs["gale_charges"]) == 2 \
		and absf(float(gs["hp"]) - 2.0) < 0.001 and str(gs["state"]) == "healthy" and g_attacks >= 8 and g_min_d < 0.9 \
		and g_end_x >= 22.85 and g_end_x <= 23.15 and StationRules.can_stand_state(st_g, g_end_x, float(gs["y"]), 0.30)
	_check("風羽行者：旋風突進 4.5 格／0.33s、全程無敵穿過裁決者（普攻/波動/爆波全免疫）、落地收勢", g_dash_ok,
		"init=%s start=%s immune=%s hp=%.1f state=%s atk=%d min_d=%.2f end_x=%.3f" % [str(g_init_ok), str(g_dash_started), str(g_wave_immune), float(gs["hp"]), str(gs["state"]), g_attacks, g_min_d, g_end_x])
	# 落地收勢 0.15s：不可移動
	var g_land_t0: float = float(gs["gale_land_t"])
	var g_x_land: float = float(gs["x"])
	_run(st_g, {"S1": {"move_x": 1.0, "move_y": 0.0}}, 0.10)
	var g_land_locked: bool = g_land_t0 > 0.05 and absf(float(gs["x"]) - g_x_land) < 0.001
	_run(st_g, {}, 0.10)
	# 段間 CD 4.5s：剛落地不可立刻再突進
	StationRules.step(st_g, {"S1": {"move_x": -1.0, "move_y": 0.0, "skill1": true}}, 1.0 / 60.0)
	var g_cd_block: bool = int(gs["gale_charges"]) == 2 and float(gs["gale_dash_t"]) <= 0.0 and g_land_locked
	_run(st_g, {}, 4.2) # 讓段間 CD 走完（實際 CD 已於突進期間同步倒數）
	StationRules.step(st_g, {"S1": {"move_x": -1.0, "move_y": 0.0, "skill1": true}}, 1.0 / 60.0)
	var g_second_start: bool = int(gs["gale_charges"]) == 1 and float(gs["gale_dash_t"]) > 0.2
	_run(st_g, {}, 0.36) # 第 2 段突進至 18.5 附近並處於落地收勢
	var g_x2_land: float = float(gs["x"])
	var g_land2_locked := false
	if float(gs["gale_land_t"]) > 0.06:
		_run(st_g, {"S1": {"move_x": 1.0, "move_y": 0.0}}, 0.05)
		g_land2_locked = absf(float(gs["x"]) - g_x2_land) < 0.001
	_run(st_g, {}, 0.25)
	# 第 3 段：消耗最後 1 層 → 之後永不再生
	while float(gs["gale_cd"]) > 0.0:
		_run(st_g, {}, 0.1)
	StationRules.step(st_g, {"S1": {"move_x": 1.0, "move_y": 0.0, "skill1": true}}, 1.0 / 60.0)
	var g_third_start: bool = int(gs["gale_charges"]) == 0 and float(gs["gale_dash_t"]) > 0.2
	_run(st_g, {}, 0.8)
	_run(st_g, {}, 6.0)
	StationRules.step(st_g, {"S1": {"move_x": -1.0, "move_y": 0.0, "skill1": true}}, 1.0 / 60.0)
	var g_no_regen: bool = int(gs["gale_charges"]) == 0 and float(gs["gale_dash_t"]) <= 0.0
	_check("風羽行者：固定 3 層不再生、4.5s 段間 CD 阻擋連發、0.15s 落地收勢鎖移動", g_cd_block and g_second_start and g_third_start and g_no_regen and absf(g_x2_land - 18.5) < 0.35,
		"cd_block=%s second=%s third=%s no_regen=%s land2_lock=%s x2=%.2f" % [str(g_cd_block), str(g_second_start), str(g_third_start), str(g_no_regen), str(g_land2_locked), g_x2_land])
	# 遇 '#' 高垣：安全停於牆前、不穿牆、落點合法
	var g_wall_x := -1
	var g_wall_y := -1
	for g_ty in range(2, StationRules.H - 2):
		for g_tx in range(6, StationRules.W - 2):
			var g_ch: String = StationRules.tile_at(g_tx, g_ty)
			if g_ch != "#" and g_ch != "=":
				continue
			var g_clear := true
			for g_k in range(1, 6):
				if StationRules.tile_at(g_tx - g_k, g_ty) != ".":
					g_clear = false
					break
			if g_clear:
				g_wall_x = g_tx
				g_wall_y = g_ty
				break
		if g_wall_x >= 0:
			break
	var g_wall_ok := false
	if g_wall_x >= 0:
		gs["x"] = float(g_wall_x) - 4.5; gs["y"] = float(g_wall_y) + 0.5; gs["facing"] = 0.0
		gs["gale_charges"] = 3; gs["gale_cd"] = 0.0; gs["gale_dash_t"] = 0.0; gs["gale_land_t"] = 0.0; gs["action"] = null
		var g_wx0: float = float(gs["x"])
		StationRules.step(st_g, {"S1": {"move_x": 1.0, "move_y": 0.0, "skill1": true}}, 1.0 / 60.0)
		for _gw in range(60):
			if float(gs["gale_dash_t"]) <= 0.0:
				break
			StationRules.step(st_g, {"S1": {"move_x": 1.0, "move_y": 0.0}}, 1.0 / 60.0)
		g_wall_ok = float(gs["gale_dash_t"]) <= 0.0 and float(gs["x"]) < float(g_wall_x) + 0.25 and float(gs["x"]) - g_wx0 >= 3.6 \
			and StationRules.can_stand_state(st_g, float(gs["x"]), float(gs["y"]), float(StationRules.CONFIG["radius"]))
	# 遇已放倒封鎖板（P4 (16,13)，北側 5 格直線暢通）：安全停於板前
	var g_pal_ok := false
	var g_pal: Dictionary = {}
	for g_pal_c in st_g["pallets"]:
		if int(g_pal_c["tx"]) == 16 and int(g_pal_c["ty"]) == 13:
			g_pal = g_pal_c
			break
	if not g_pal.is_empty():
		g_pal["state"] = "dropped"
		gs["x"] = 16.5; gs["y"] = 9.0; gs["facing"] = PI * 0.5
		gs["gale_charges"] = 3; gs["gale_cd"] = 0.0; gs["gale_dash_t"] = 0.0; gs["gale_land_t"] = 0.0; gs["action"] = null
		StationRules.step(st_g, {"S1": {"move_x": 0.0, "move_y": 1.0, "skill1": true}}, 1.0 / 60.0)
		for _gp in range(60):
			if float(gs["gale_dash_t"]) <= 0.0:
				break
			StationRules.step(st_g, {"S1": {"move_x": 0.0, "move_y": 1.0}}, 1.0 / 60.0)
		g_pal_ok = float(gs["gale_dash_t"]) <= 0.0 and float(gs["y"]) <= 12.82 and float(gs["y"]) >= 12.4 \
			and StationRules.can_stand_state(st_g, float(gs["x"]), float(gs["y"]), float(StationRules.CONFIG["radius"]))
	_check("風羽行者：旋風突進遇高/矮垣或已倒封鎖板安全停於牆前（不穿牆、落點合法）", g_wall_ok and g_pal_ok,
		"wall=(%d,%d) wall_ok=%s pal_ok=%s x=%.2f y=%.2f" % [g_wall_x, g_wall_y, str(g_wall_ok), str(g_pal_ok), float(gs["x"]), float(gs["y"])])

	# J2) 賢者：自修律動（15s 內解印 130%、完整解印返還 4s 充能、中斷不返還）＋充能上限 2／開局 1／每 20s +1
	var st_sg := StationRules.create_match({"seed": 71, "hunter_role": "wave_warden", "survivor_roles": ["sage", "base_runner", "base_runner", "base_runner"]})
	_park_others(st_sg, "S1")
	var sgs := StationRules.get_player(st_sg, "S1")
	sgs["x"] = 11.5; sgs["y"] = 3.2
	var sg_init_ok: bool = int(sgs["sage_charges"]) == 1 and absf(float(sgs["sage_charge_t"])) < 0.001
	_run(st_sg, {"S1": {"interact": true}}, 2.0)
	var sg_m0: Dictionary = st_sg["machines"][0]
	var sg_pa: float = float(sg_m0["progress"])
	_run(st_sg, {"S1": {"interact": true}}, 5.0)
	var sg_pb: float = float(sg_m0["progress"])
	var sg_base_rate: float = (sg_pb - sg_pa) / 5.0
	_run(st_sg, {"S1": {"interact": true, "skill1": true}}, 1.0 / 60.0)
	var sg_self_on: bool = float(sgs["sage_self_t"]) > 14.5 and int(sgs["sage_charges"]) == 0 and float(sgs["sage_cast_cd"]) > 5.5
	var sg_pc: float = float(sg_m0["progress"])
	var sg_refund0 := 0
	for sg_ev0 in st_sg["events"]:
		if str(sg_ev0["kind"]) == "skill_sage_refund":
			sg_refund0 += 1
	_run(st_sg, {"S1": {"interact": true}}, 10.0)
	var sg_pd: float = float(sg_m0["progress"])
	var sg_ratio: float = ((sg_pd - sg_pc) / 10.0) / sg_base_rate if sg_base_rate > 0.00001 else 0.0
	_run(st_sg, {"S1": {"interact": true}}, 5.15) # 律動 15s 結束仍在解印 → 返還 4s 充能（此時自然充能已 +1、充能進度 4.02s）
	var sg_refund1 := 0
	for sg_ev1 in st_sg["events"]:
		if str(sg_ev1["kind"]) == "skill_sage_refund":
			sg_refund1 += 1
	var sg_refund_ok: bool = sg_refund1 == sg_refund0 + 1 and int(sgs["sage_charges"]) == 1 and float(sgs["sage_charge_t"]) >= 5.6 and float(sgs["sage_charge_t"]) <= 6.3
	# 第二次律動：中斷解印 → 不返還 4s
	_run(st_sg, {"S1": {"interact": true, "skill1": true}}, 1.0 / 60.0)
	var sg_self2_ok: bool = float(sgs["sage_self_t"]) > 14.5 and int(sgs["sage_charges"]) == 0
	_run(st_sg, {"S1": {"interact": true}}, 5.0)
	_run(st_sg, {}, 1.0) # 中斷
	_run(st_sg, {"S1": {"interact": true}}, 9.1)
	var sg_refund2 := 0
	for sg_ev2 in st_sg["events"]:
		if str(sg_ev2["kind"]) == "skill_sage_refund":
			sg_refund2 += 1
	# 中斷後不返還：若誤返還 4s，充能進度會由 ~1s 跳到 ~5s（且很快觸發下一次 +1）
	var sg_no_refund_interrupt: bool = sg_refund2 == sg_refund1 and int(sgs["sage_charges"]) <= 1 and float(sgs["sage_charge_t"]) < 2.0 and float(sgs["sage_self_t"]) <= 0.001
	# 充能上限 2：自然回滿後停在 2 且不再累積
	_run(st_sg, {}, 22.0)
	_run(st_sg, {}, 5.0)
	var sg_cap_ok: bool = int(sgs["sage_charges"]) == 2 and absf(float(sgs["sage_charge_t"])) < 0.001
	_check("賢者：自修律動 15s 解印 130%＋完整解印返還 4s 充能、中斷不返還＋充能上限 2/開局 1/每 20s +1",
		sg_init_ok and sg_self_on and absf(sg_ratio - 1.30) < 0.06 and sg_refund_ok and sg_self2_ok and sg_no_refund_interrupt and sg_cap_ok,
		"init=%s on=%s ratio=%.3f refund=%s self2=%s no_ref=%s cap=%s ch=%d ct=%.2f" % [str(sg_init_ok), str(sg_self_on), sg_ratio, str(sg_refund_ok), str(sg_self2_ok), str(sg_no_refund_interrupt), str(sg_cap_ok), int(sgs["sage_charges"]), float(sgs["sage_charge_t"])])

	# J3) 賢者：傳導減 CD（全圖指定隊友、-35%／上限 8s／地板 3s、固定層數不回充、30s 窗口第2次遞減、第3次免疫）
	var st_sl := StationRules.create_match({"seed": 72, "hunter_role": "wave_warden", "survivor_roles": ["sage", "knight", "rockwall_guardian", "gale_feather"]})
	_park_others(st_sl, "S1")
	var sgl := StationRules.get_player(st_sl, "S1")
	var alk := StationRules.get_player(st_sl, "S2")
	var alrw := StationRules.get_player(st_sl, "S3")
	var alg := StationRules.get_player(st_sl, "S4")
	alg["gale_cd"] = 10.0
	alg["gale_charges"] = 1
	_run(st_sl, {"S1": {"skill2": true, "skill2_target_id": "S4"}}, 1.0 / 60.0)
	var sl_g_ok: bool = absf(float(alg["gale_cd"]) - 6.5) < 0.06 and int(alg["gale_charges"]) == 1 and int(sgl["sage_charges"]) == 0
	var sl_castcd_ok: bool = absf(float(sgl["sage_cast_cd"]) - 6.0) < 0.05
	# 施放間隔 6s：立即再按 R 應失敗且不扣充能
	sgl["sage_charges"] = 2
	var sl_interval_ok := true
	StationRules.step(st_sl, {"S1": {"skill2": true, "skill2_target_id": "S2"}}, 1.0 / 60.0)
	if int(sgl["sage_charges"]) != 2:
		sl_interval_ok = false
	sgl["sage_cast_cd"] = 0.0
	# 第 1 次對騎士：上限 8s → shield_cd 40→32（slash_cd 30 因 8s 預算用盡不變、精力與固定層數不動）
	alk["shield_cd"] = 40.0; alk["slash_cd"] = 30.0; alk["stamina"] = 3.0
	_run(st_sl, {"S1": {"skill2": true, "skill2_target_id": "S2"}}, 1.0 / 60.0)
	var sl_cap1_ok: bool = absf(float(alk["shield_cd"]) - 32.0) < 0.06 and absf(float(alk["slash_cd"]) - 30.0) < 0.06 and absf(float(alk["stamina"]) - 3.0) < 0.01 and int(sgl["sage_charges"]) == 1
	# 26s? 6.1s 後第 2 次對同一騎士：30s 內遞減 → 上限 4s → shield 40→36
	_run(st_sl, {}, 6.1)
	alk["shield_cd"] = 40.0; alk["slash_cd"] = 30.0
	_run(st_sl, {"S1": {"skill2": true, "skill2_target_id": "S2"}}, 1.0 / 60.0)
	var sl_cap2_ok: bool = absf(float(alk["shield_cd"]) - 36.0) < 0.06 and absf(float(alk["slash_cd"]) - 30.0) < 0.06 and int(sgl["sage_charges"]) == 0
	# 等自然充能 +1（~20s）後第 3 次對同一騎士（30s 窗口內第 3 次）→ 免疫：不扣充能、不減 CD
	_run(st_sl, {}, 14.0)
	alk["shield_cd"] = 40.0; alk["slash_cd"] = 30.0
	_run(st_sl, {"S1": {"skill2": true, "skill2_target_id": "S2"}}, 1.0 / 60.0)
	var sl_block_ok: bool = int(sgl["sage_charges"]) == 1 and absf(float(alk["shield_cd"]) - 40.0) < 0.03
	# 改對磐岩衛士（首次指向、地板 3.0s）：bastion_cd 4.0 → 只減 1.0 → 3.0；固定 stomp 層數 2 不回充/不加速
	alrw["bastion_cd"] = 4.0; alrw["stomp_charges"] = 2.0; alrw["stomp_min_cd"] = 0.0
	_run(st_sl, {"S1": {"skill2": true, "skill2_target_id": "S3"}}, 1.0 / 60.0)
	var sl_floor_ok: bool = absf(float(alrw["bastion_cd"]) - 3.0) < 0.06 and absf(float(alrw["stomp_charges"]) - 2.0) < 0.001 and int(sgl["sage_charges"]) == 0
	# 加速磐岩衛士踐踏／騎士精力「下一層」充能進度（不補已消耗層數）
	alrw["stomp_charges"] = 1.0; alrw["stomp_min_cd"] = 0.0
	var sl_plan_rw: Dictionary = StationRoles._sage_link_plan(alrw, 1.0)
	var sl_plan_rw_ok: bool = absf(float(sl_plan_rw.get("total", 0.0)) - 6.3) < 0.01 and absf(float(sl_plan_rw["changes"].get("stomp_charges", 0.0)) - 1.35) < 0.01
	alk["stamina"] = 2.0; alk["shield_cd"] = 0.0; alk["slash_cd"] = 0.0
	var sl_plan_k: Dictionary = StationRoles._sage_link_plan(alk, 1.0)
	var sl_plan_k_ok: bool = absf(float(sl_plan_k.get("total", 0.0)) - 4.9) < 0.01 and absf(float(sl_plan_k["changes"].get("stamina", 0.0)) - 2.35) < 0.01
	_check("賢者：傳導減 CD 全圖指定（-35%/上限8s/地板3s/固定層數不回充）＋30s 內同隊友第2次遞減(-17.5%/4s)、第3次免疫＋加速下層充能",
		sl_g_ok and sl_castcd_ok and sl_interval_ok and sl_cap1_ok and sl_cap2_ok and sl_block_ok and sl_floor_ok and sl_plan_rw_ok and sl_plan_k_ok,
		"g=%s castcd=%s int=%s cap1=%s cap2=%s block=%s floor=%s rw=%s k=%s shield=%.2f bastion_cd=%.2f" % [str(sl_g_ok), str(sl_castcd_ok), str(sl_interval_ok), str(sl_cap1_ok), str(sl_cap2_ok), str(sl_block_ok), str(sl_floor_ok), str(sl_plan_rw_ok), str(sl_plan_k_ok), float(alk["shield_cd"]), float(alrw["bastion_cd"])])

	# J4) 賢者代價：受擊加速縮短至 1.5s、翻越耗時 ×1.12（-12%）
	var st_sv := StationRules.create_match({"seed": 73, "hunter_role": "wave_warden", "survivor_roles": ["sage", "base_runner", "base_runner", "base_runner"]})
	_park_others(st_sv, "S1")
	var r_sv := StationRules.regulator_of(st_sv)
	var sv := StationRules.get_player(st_sv, "S1")
	r_sv["x"] = 10.5; r_sv["y"] = 3.2; r_sv["facing"] = 0.0; r_sv["recovery"] = 0.0
	sv["x"] = 11.5; sv["y"] = 3.2; sv["hp"] = 2.0; sv["state"] = "healthy"
	_run(st_sv, {"R": {"aim": 0.0, "attack": true}}, 1.0 / 60.0)
	var sv_boost_ok: bool = str(sv["state"]) == "injured" and absf(float(sv["boost"]) - 1.5) < 0.04
	var sv_vault_ok := false
	for sv_w in StationRules.WINDOW_DEFS:
		var sv_wx: float = float(sv_w["x"])
		var sv_wy: float = float(sv_w["y"])
		var sv_ns: bool = (str(sv_w["orient"]) == "ns")
		for sv_side in [-1.0, 1.0]:
			var sv_spx: float = sv_wx + (sv_side * 0.92 if sv_ns else 0.35)
			var sv_spy: float = sv_wy + (0.35 if sv_ns else sv_side * 0.92)
			if not StationRules.can_stand_state(st_sv, sv_spx, sv_spy, 0.30):
				continue
			sv["x"] = sv_spx; sv["y"] = sv_spy; sv["state"] = "healthy"; sv["hp"] = 2.0; sv["action"] = null; sv["boost"] = 0.0; sv["invuln"] = 0.0
			r_sv["x"] = 27.5; r_sv["y"] = 20.5; r_sv["recovery"] = 0.0
			var sv_mvx: float = -sv_side if sv_ns else 0.0
			var sv_mvy: float = 0.0 if sv_ns else -sv_side
			StationRules.step(st_sv, {"S1": {"interact": true, "move_x": sv_mvx, "move_y": sv_mvy}}, 1.0 / 60.0)
			var sv_act = sv["action"]
			if sv_act is Dictionary and str(sv_act.get("type", "")) == "vault_window":
				if absf(float(sv_act["duration"]) - float(StationRules.CONFIG["window_vault_surv_time"]) * 1.12) < 0.01:
					sv_vault_ok = true
					break
		if sv_vault_ok:
			break
	_check("賢者代價：受擊加速僅 1.5s、翻越耗時 ×1.12（-12%）", sv_boost_ok and sv_vault_ok,
		"boost=%.3f state=%s vault=%s" % [float(sv["boost"]), str(sv["state"]), str(sv_vault_ok)])

	# K) BO1 禁選：6 破陣者池由裁決者禁 2→4 出戰；2 裁決者池由破陣者禁 1→1 出戰
	var bo_pool_s: Array = StationRoles.bo1_survivor_pool()
	var bo_pool_h: Array = StationRoles.bo1_hunter_pool()
	var bo_r1: Dictionary = StationRoles.resolve_bo1_bans(20261230, {})
	var bo_distinct := {}
	for bo_sid1 in bo_r1["survivors"]:
		bo_distinct[str(bo_sid1)] = true
	var bo_valid1: bool = bo_pool_s.size() == 6 and bo_pool_h.size() == 2 and bo_r1["hunter_bans"].size() == 2 and bo_r1["survivors"].size() == 4 and bo_distinct.size() == 4 and bo_r1["survivor_bans"].size() == 1 and str(bo_r1["hunter"]) in bo_pool_h and bool(bo_r1["valid"])
	if bo_valid1:
		for bo_sid2 in bo_r1["survivors"]:
			if (str(bo_sid2) in bo_r1["hunter_bans"]) or not (str(bo_sid2) in bo_pool_s):
				bo_valid1 = false
		if str(bo_r1["hunter"]) in bo_r1["survivor_bans"]:
			bo_valid1 = false
	var bo_r1b: Dictionary = StationRoles.resolve_bo1_bans(20261230, {})
	var bo_det: bool = bo_r1b["hunter_bans"] == bo_r1["hunter_bans"] and bo_r1b["survivor_bans"] == bo_r1["survivor_bans"] and str(bo_r1b["hunter"]) == str(bo_r1["hunter"])
	var bo_rp: Dictionary = StationRoles.resolve_bo1_bans(20261230, {"protected_survivor": "sage", "protected_hunter": "cerberus"})
	var bo_prot: bool = str(bo_rp["hunter"]) == "cerberus" and str(bo_rp["survivors"][0]) == "sage" and not ("sage" in bo_rp["hunter_bans"]) and bo_rp["survivor_bans"] == ["wave_warden"]
	var bo_re: Dictionary = StationRoles.resolve_bo1_bans(7, {"hunter_bans": ["gale_feather", "sage"], "survivor_bans": ["cerberus"]})
	var bo_expl: bool = str(bo_re["hunter"]) == "wave_warden" and bo_re["survivors"] == ["revenant", "rockwall_guardian", "knight", "ascetic"] and bool(bo_re["valid"])
	_check("BO1 禁選：6 破陣者池禁 2→4、2 裁決者池禁 1→1＋種子可重現＋玩家角色受保護＋顯式禁選",
		bo_valid1 and bo_det and bo_prot and bo_expl,
		"valid=%s det=%s prot=%s expl=%s" % [str(bo_valid1), str(bo_det), str(bo_prot), str(bo_expl)])
	var st_bo := StationRules.create_match({"seed": 99, "bo1": true, "protected_survivor": "gale_feather", "protected_hunter": "cerberus"})
	var bo_survs: Array = []
	for bo_p in StationRules.survivor_list(st_bo):
		bo_survs.append(str(bo_p["char_id"]))
	var bo_ev_ok := false
	for bo_ev in st_bo["events"]:
		if str(bo_ev["kind"]) == "bo1_bans":
			bo_ev_ok = true
	var bo_match_ok: bool = str(st_bo["players"][0]["char_id"]) == "cerberus" and bo_survs.size() == 4 and str(bo_survs[0]) == "gale_feather" and st_bo["bo1"] != null and not ("gale_feather" in st_bo["bo1"]["hunter_bans"]) and st_bo["bo1"]["survivor_bans"] == ["wave_warden"] and bo_ev_ok
	var st_bo2 := StationRules.create_match({"seed": 5, "bo1": true, "hunter_bans": ["sage", "gale_feather"], "survivor_bans": ["cerberus"]})
	var bo2_survs: Array = []
	for bo_p2 in StationRules.survivor_list(st_bo2):
		bo2_survs.append(str(bo_p2["char_id"]))
	var bo_expl_match_ok: bool = str(st_bo2["players"][0]["char_id"]) == "wave_warden" and bo2_survs == ["revenant", "rockwall_guardian", "knight", "ascetic"]
	_check("create_match BO1：受保護角色不被禁（S1=玩家選角、裁決者=玩家選角）、顯式禁選生效、寫入 state.bo1 與 bo1_bans 事件",
		bo_match_ok and bo_expl_match_ok,
		"match=%s survs=%s hunter=%s expl_match=%s" % [str(bo_match_ok), str(bo_survs), str(st_bo["players"][0]["char_id"]), str(bo_expl_match_ok)])

	# ===== 足跡系統（心跳範圍內移動留痕；多人交疊混雜；公開資訊不洩漏身分）=====
	var run_s := _find_open_run(5)
	var ox: float = float(run_s.x) + 0.5
	var oy: float = float(run_s.y) + 0.5
	var fp_base_opts := {"seed": 31, "basement": "nw", "hunter_role": "wave_warden", "survivor_roles": ["base_runner", "base_runner", "base_runner", "base_runner"]}
	var st_fp := StationRules.create_match(fp_base_opts)
	_park_others(st_fp, "S1")
	var s1_fp: Dictionary = StationRules.get_player(st_fp, "S1")
	var reg_fp: Dictionary = StationRules.regulator_of(st_fp)
	s1_fp["x"] = ox; s1_fp["y"] = oy
	reg_fp["x"] = ox + 3.6; reg_fp["y"] = oy
	var fp_move_r := {"S1": {"move_x": 1.0, "move_y": 0.0}}
	_run(st_fp, fp_move_r, 1.5)
	var fp_list: Array = st_fp["footprints"]
	var fp_dir_ok: bool = fp_list.size() >= 4
	var fp_who_ok: bool = true
	var fp_clean_ok: bool = true
	for f in fp_list:
		if str(f.get("who", "")) != "S1":
			fp_who_ok = false
		if bool(f.get("mixed", true)):
			fp_clean_ok = false
		if absf(float(f.get("dx", 0.0)) - 1.0) > 0.01 or absf(float(f.get("dy", 0.0))) > 0.02:
			fp_dir_ok = false
	var fp_stride_ok: bool = fp_list.size() >= 4
	for fi in range(1, fp_list.size()):
		var d_st: float = StationRules._dist(float(fp_list[fi - 1]["x"]), float(fp_list[fi - 1]["y"]), float(fp_list[fi]["x"]), float(fp_list[fi]["y"]))
		if absf(d_st - float(st_fp["config"]["footprint_stride"])) > 0.06:
			fp_stride_ok = false
	_check("足跡：心跳內 healthy 破陣者移動留印（步幅 0.62／方向一致／單人時全為乾淨）",
		run_s.x >= 0 and fp_dir_ok and fp_who_ok and fp_clean_ok and fp_stride_ok,
		"run=%s n=%d dir=%s who=%s clean=%s stride=%s" % [str(run_s), fp_list.size(), str(fp_dir_ok), str(fp_who_ok), str(fp_clean_ok), str(fp_stride_ok)])

	# 靜止不留印（既有足跡保留）
	var fp_before_still: int = fp_list.size()
	_run(st_fp, {}, 0.6)
	var fp_still_ok: bool = int(st_fp["footprints"].size()) == fp_before_still and fp_before_still > 0

	# 埋地／土堡上／倒地／心跳半徑外：移動也不留印
	s1_fp["x"] = ox; s1_fp["y"] = oy
	s1_fp["fp_accum"] = 0.0
	s1_fp["burrowed"] = true
	st_fp["footprints"] = []
	_run(st_fp, fp_move_r, 0.8)
	var fp_burrow_ok: bool = (float(s1_fp["x"]) - ox) > 0.5 and st_fp["footprints"].is_empty()
	s1_fp["burrowed"] = false
	s1_fp["x"] = ox; s1_fp["y"] = oy; s1_fp["fp_accum"] = 0.0
	s1_fp["on_bastion"] = true
	st_fp["footprints"] = []
	_run(st_fp, fp_move_r, 0.5)
	var fp_bastion_ok: bool = st_fp["footprints"].is_empty()
	s1_fp["on_bastion"] = false
	s1_fp["x"] = ox; s1_fp["y"] = oy; s1_fp["fp_accum"] = 0.0
	s1_fp["state"] = "downed"
	s1_fp["bleedout"] = 200.0
	st_fp["footprints"] = []
	_run(st_fp, fp_move_r, 0.5)
	var fp_downed_ok: bool = st_fp["footprints"].is_empty()
	s1_fp["state"] = "healthy"

	# 心跳半徑外（> 11 格）移動不留印；回到心跳內又恢復留印
	var far_pt := Vector2(-1.0, -1.0)
	for ty_f in range(1, StationRules.H - 1):
		for tx_f in range(1, StationRules.W - 1):
			var fx: float = float(tx_f) + 0.5
			var fy: float = float(ty_f) + 0.5
			if StationRules._dist(ox, oy, fx, fy) > 15.0 and StationRules.can_stand_state(st_fp, fx, fy, 0.30):
				far_pt = Vector2(fx, fy)
				break
		if far_pt.x > 0.0:
			break
	s1_fp["x"] = ox; s1_fp["y"] = oy; s1_fp["fp_accum"] = 0.0
	reg_fp["x"] = far_pt.x; reg_fp["y"] = far_pt.y
	st_fp["footprints"] = []
	_run(st_fp, fp_move_r, 0.8)
	var fp_out_ok: bool = (float(s1_fp["x"]) - ox) > 0.5 and st_fp["footprints"].is_empty()
	s1_fp["x"] = ox; s1_fp["y"] = oy; s1_fp["fp_accum"] = 0.0
	reg_fp["x"] = ox + 3.6; reg_fp["y"] = oy
	st_fp["footprints"] = []
	_run(st_fp, fp_move_r, 1.0)
	var fp_back_ok: bool = st_fp["footprints"].size() >= 2
	_check("足跡：靜止不留新印／埋地・土堡上・倒地・心跳半徑外皆不留印，回到心跳內恢復",
		fp_still_ok and fp_burrow_ok and fp_bastion_ok and fp_downed_ok and fp_out_ok and fp_back_ok,
		"still=%s burrow=%s bastion=%s downed=%s out=%s back=%s far=%s" % [str(fp_still_ok), str(fp_burrow_ok), str(fp_bastion_ok), str(fp_downed_ok), str(fp_out_ok), str(fp_back_ok), str(far_pt)])

	# 5 秒生命週期：靜止等待後全部淡出
	_run(st_fp, {}, 5.2)
	_check("足跡：存活 footprint_lifetime（5s）後自動過期清除", st_fp["footprints"].is_empty(), "left=%d" % st_fp["footprints"].size())

	# 多人交疊 → 混雜（mixed）；分開後新印恢復乾淨；公開資訊不含 who
	var st_mx := StationRules.create_match(fp_base_opts)
	_park_others(st_mx, "S1")
	var m1: Dictionary = StationRules.get_player(st_mx, "S1")
	var m2: Dictionary = StationRules.get_player(st_mx, "S2")
	var mreg: Dictionary = StationRules.regulator_of(st_mx)
	m1["x"] = ox + 1.0; m1["y"] = oy
	m2["x"] = ox; m2["y"] = oy
	mreg["x"] = ox + 4.5; mreg["y"] = oy
	var mx_go := {"S1": {"move_x": 1.0, "move_y": 0.0}, "S2": {"move_x": 1.0, "move_y": 0.0}}
	_run(st_mx, mx_go, 1.2)
	var mx_prints: Array = st_mx["footprints"]
	var mx_has_1 := false
	var mx_has_2 := false
	var mx_all_mixed := mx_prints.size() >= 6
	for f in mx_prints:
		if str(f.get("who", "")) == "S1":
			mx_has_1 = true
		if str(f.get("who", "")) == "S2":
			mx_has_2 = true
		if not bool(f.get("mixed", false)):
			mx_all_mixed = false
	# 分開後（S2 靜止、S1 獨行）新印乾淨
	m1["x"] = ox + 1.0; m1["y"] = oy; m1["fp_accum"] = 0.0; m1["fp_seq"] = 0
	m2["x"] = ox; m2["y"] = oy; m2["fp_accum"] = 0.0; m2["fp_seq"] = 0
	st_mx["footprints"] = []
	_run(st_mx, {"S1": {"move_x": 1.0, "move_y": 0.0}}, 1.0)
	var solo_prints: Array = st_mx["footprints"]
	var solo_clean: bool = solo_prints.size() >= 2
	for f in solo_prints:
		if bool(f.get("mixed", true)) or str(f.get("who", "")) != "S1":
			solo_clean = false
	var obs_r: Dictionary = StationRules.observe_for_regulator(st_mx)
	var pub_fp: Array = obs_r.get("footprints", [])
	var pub_keys: Array = ["age", "dir_x", "dir_y", "fresh", "leading", "mixed", "x", "y"]
	var pub_ok: bool = pub_fp.size() == solo_prints.size() and pub_fp.size() > 0
	for pf in pub_fp:
		var kk: Array = pf.keys()
		kk.sort()
		if kk != pub_keys or pf.has("who") or pf.has("id") or pf.has("char_id"):
			pub_ok = false
		var fr: float = float(pf.get("fresh", -1.0))
		if fr < 0.0 or fr > 1.0 or bool(pf.get("leading", false)) != (fr >= 0.80):
			pub_ok = false
	var obs_s: Dictionary = StationRules.observe_for_survivor(st_mx, "S1")
	_check("足跡：雙人同行全部標記混雜（mixed）、分開後新印恢復乾淨、公開資訊不含 who／破陣者視角無足跡",
		mx_has_1 and mx_has_2 and mx_all_mixed and solo_clean and pub_ok and not obs_s.has("footprints"),
		"n=%d has1=%s has2=%s all_mixed=%s solo=%d solo_clean=%s pub=%s" % [mx_prints.size(), str(mx_has_1), str(mx_has_2), str(mx_all_mixed), solo_prints.size(), str(solo_clean), str(pub_ok)])

	# 裁決者 Bot 追蹤足跡（所有破陣者皆不在直視視野內時，仍沿最新足跡追擊）
	for so in StationRules.survivor_list(st_mx):
		so["state"] = "escaped"
	# 足跡已生成；把監管者移到跑道起點，避免一開始就落在外推目標的到達半徑內。
	mreg["x"] = ox
	mreg["y"] = oy
	_check("足跡追蹤測試起點可站立", StationRules.can_stand_state(st_mx, ox, oy, 0.30))
	var ctrl_fp := StationBots.create_controllers("normal")
	var fp_inp: Dictionary = StationBots.step_regulator(st_mx, ctrl_fp["R"])
	var fp_mv: float = sqrt(float(fp_inp.get("move_x", 0.0)) * float(fp_inp.get("move_x", 0.0)) + float(fp_inp.get("move_y", 0.0)) * float(fp_inp.get("move_y", 0.0)))
	_check("足跡：裁決者 Bot 在無直視目標時讀取公開足跡並回傳 track_footprints 移動",
		str(ctrl_fp["R"].get("intent", "")) == "track_footprints" and fp_mv > 0.3,
		"intent=%s mv=%.2f prints=%d" % [str(ctrl_fp["R"].get("intent", "")), fp_mv, solo_prints.size()])

	# J5) 苦行僧（主修機／挨打灌機傳條）：受擊攢條＋本人直灌+20%＋近距傳遞隊友灌注+12%＋越修越快
	var st_as := StationRules.create_match({"seed": 81, "hunter_role": "wave_warden", "survivor_roles": ["ascetic", "base_runner", "base_runner", "base_runner"]})
	_park_others(st_as, "S1")
	var r_as := StationRules.regulator_of(st_as)
	var s_as := StationRules.get_player(st_as, "S1")
	var s_as2 := StationRules.get_player(st_as, "S2")
	r_as["x"] = 20.5; r_as["y"] = 13.5; r_as["facing"] = 0.0; r_as["recovery"] = 0.0
	s_as["x"] = 21.8; s_as["y"] = 13.5
	_run(st_as, {"R": {"aim": 0.0, "attack": true}}, 1.0 / 60.0)
	var as_bar_gain: bool = absf(float(s_as["ascetic_bars"]) - 1.0) < 0.01
	s_as["x"] = 11.5; s_as["y"] = 3.2; s_as["invuln"] = 0.0; s_as["boost"] = 0.0; s_as["action"] = null
	r_as["x"] = 48.5; r_as["y"] = 30.5
	var as_need: float = float(st_as["config"]["machine_decode_time"])
	st_as["machines"][0]["progress"] = 0.0
	_run(st_as, {"S1": {"skill1": true}}, 1.0 / 60.0)
	_run(st_as, {}, 0.65)
	var as_infuse_ok: bool = absf(float(st_as["machines"][0]["progress"]) - as_need * 0.20) < 0.15 and float(s_as["ascetic_bars"]) < 0.01
	s_as["ascetic_bars"] = 1.0
	s_as2["x"] = 12.2; s_as2["y"] = 3.2; s_as2["state"] = "healthy"
	_run(st_as, {"S1": {"skill2": true}}, 1.0 / 60.0)
	var as_xfer_ok: bool = int(s_as2["ascetic_gifted_bars"]) == 1 and float(s_as["ascetic_bars"]) < 0.01
	var p_before_g: float = float(st_as["machines"][0]["progress"])
	_run(st_as, {"S2": {"use_gifted_bar": true}}, 1.0 / 60.0)
	_run(st_as, {}, 0.65)
	var as_gifted_ok: bool = absf((float(st_as["machines"][0]["progress"]) - p_before_g) - as_need * 0.10) < 0.15 and int(s_as2["ascetic_gifted_bars"]) == 0
	_check("苦行僧：受擊累積苦行條＋0.6s本人直灌+20%＋近距傳遞隊友灌注+10%(10/30/50規則)",
		as_bar_gain and as_infuse_ok and as_xfer_ok and as_gifted_ok,
		"bar=%s inf=%s xfer=%s gift=%s" % [str(as_bar_gain), str(as_infuse_ok), str(as_xfer_ok), str(as_gifted_ok)])

	# 空間骨架驗證：所有地面封印尖刺皆遠離封印石（>= 4.0 格，防止 AI 與玩家修機／救人誤按！）
	var near_cm: Array = []
	for cd_s in StationRules.CHAIR_DEFS:
		for md_s in StationRules.MACHINE_DEFS:
			var d_cm: float = StationRules._dist(float(cd_s["x"]), float(cd_s["y"]), float(md_s["x"]), float(md_s["y"]))
			if d_cm < 4.0:
				near_cm.append("%s-%s=%.1f" % [str(cd_s["id"]), str(md_s["id"]), d_cm])
	_check("所有地面封印尖刺皆與封印石保持安全距離（>= 4.0 格防誤按）", near_cm.is_empty(), str(near_cm))

	# 裂隙（地窖）狀態機驗證：修 2 機顯現 → 僅剩 1 人敞開 → 走入直接撤離！
	var st_ht := StationRules.create_match({"seed": 88})
	var h_init: bool = str(st_ht["hatch"]["state"]) == "hidden"
	st_ht["machines"][0]["done"] = true; st_ht["machines"][1]["done"] = true; st_ht["machines_done"] = 2
	_run(st_ht, {}, 1.0 / 60.0)
	var h_closed: bool = str(st_ht["hatch"]["state"]) == "closed"
	for hi_s in range(3):
		StationRules.get_player(st_ht, "S%d" % (hi_s + 1))["state"] = "eliminated"
	st_ht["eliminated"] = 3
	_run(st_ht, {}, 1.0 / 60.0)
	var h_open: bool = str(st_ht["hatch"]["state"]) == "open"
	var s4_h := StationRules.get_player(st_ht, "S4")
	s4_h["x"] = float(st_ht["hatch"]["x"]); s4_h["y"] = float(st_ht["hatch"]["y"])
	_run(st_ht, {}, 1.0 / 60.0)
	var h_esc: bool = str(s4_h["state"]) == "escaped" and st_ht["phase"] == "over"
	_check("裂隙（地窖）：修2機顯現 → 僅剩1人敞開 → 走入直接逃脫結算", h_init and h_closed and h_open and h_esc,
		"init=%s cl=%s op=%s esc=%s" % [str(h_init), str(h_closed), str(h_open), str(h_esc)])

	# 碰撞箱 1:1 精準對齊驗證：巨石實體碰撞＋擋視線、矮牆緊貼無空氣牆、矮牆與相鄰尖刺縫隙可順暢穿過
	var r_col: float = float(StationRules.CONFIG["radius"])
	var bld_ok := true
	var bld_sight_ok := true
	var bld_msg := ""
	for pr in StationRules.WORLD_PROPS:
		if str(pr["kind"]) != "boulder_rock":
			continue
		var bx: float = float(pr["x"])
		var by: float = float(pr["y"])
		if StationRules.can_stand(bx, by, r_col):
			bld_ok = false
			bld_msg = "boulder walkable at (%.1f,%.1f)" % [bx, by]
		if StationRules.trace_sight(bx - 1.2, by, bx + 1.2, by) != StationRules.WALL_HIGH:
			bld_sight_ok = false
			bld_msg = "boulder no WALL_HIGH sight block at (%.1f,%.1f)" % [bx, by]
	_check("巨石與 3D 物件 1:1 碰撞箱：禁止穿模走進石頭內＋高牆級視線遮擋", bld_ok and bld_sight_ok, bld_msg)

	# 矮牆 '=' 碰撞箱精準對齊 0.075 格（0.27m），人物 radius=0.20 時距牆心 0.30 格可站立（零空氣牆！）
	var hw_exact_ok := false
	for ty_hw in range(2, StationRules.H - 2):
		for tx_hw in range(2, StationRules.W - 2):
			if StationRules.tile_at(tx_hw, ty_hw) == "=" and StationRules.tile_at(tx_hw, ty_hw + 1) == "." and StationRules.tile_at(tx_hw - 1, ty_hw) == "=" and StationRules.tile_at(tx_hw + 1, ty_hw) == "=":
				var cx_hw := float(tx_hw) + 0.5
				var cy_hw := float(ty_hw) + 0.5
				if not StationRules.can_stand(cx_hw, cy_hw + 0.22, r_col) and StationRules.can_stand(cx_hw, cy_hw + 0.30, r_col):
					hw_exact_ok = true
					break
		if hw_exact_ok:
			break
	# 檢查所有出生點均不被 WORLD_PROPS 或牆體卡住
	var sp_clean := true
	var sp_msg := ""
	for sp_pre in StationRules.SPAWN_PRESETS:
		var h_sp: Dictionary = sp_pre["hunter"]
		if not StationRules.can_stand(float(h_sp["x"]), float(h_sp["y"]), r_col):
			sp_clean = false; sp_msg = "hunter spawn blocked in " + str(sp_pre["id"])
		for sv_sp in sp_pre["survivors"]:
			if not StationRules.can_stand(float(sv_sp[0]), float(sv_sp[1]), r_col):
				sp_clean = false; sp_msg = "surv spawn blocked in " + str(sp_pre["id"])
	_check("矮牆 1:1 精準碰撞箱（零空氣牆）＋全部出生點與 3D 物件無重疊卡死", hw_exact_ok and sp_clean, "hw=%s sp=%s %s" % [str(hw_exact_ok), str(sp_clean), sp_msg])

	# 驗證 12 格區域選點全數候選點皆可合法站立（絕不刷進巨石／殘垣卡死）＋監管掛機時 4 名破陣者 Bot 能全數修完 5 機並逃生！
	var grid_all_ok := true
	var grid_bad := ""
	for gc in range(12):
		var cands_g: Array = StationRoles.get_cell_candidates(gc)
		if cands_g.is_empty():
			grid_all_ok = false; grid_bad = "empty cell %d" % gc; break
		for cv in cands_g:
			if not StationRules.can_stand(float(cv.x), float(cv.y), r_col):
				grid_all_ok = false; grid_bad = "blocked cell %d at (%.1f,%.1f)" % [gc, float(cv.x), float(cv.y)]; break
		if not grid_all_ok:
			break
	var st_afk := StationRules.create_match({"seed": 77, "surv_cells": [0, 3, 8, 11], "hunter_cell": 5})
	var ctrls_afk := StationBots.create_controllers("normal")
	var afk_ticks := 0
	while st_afk["phase"] == "playing" and afk_ticks < 60 * 320:
		# 監管者全程掛機（空輸入），4 名破陣者正常由 Bot 控制
		var inps_afk := {"R": {}}
		for sp_a in StationRules.survivor_list(st_afk):
			var sid_a: String = str(sp_a["id"])
			inps_afk[sid_a] = StationBots.step_survivor(st_afk, sp_a, ctrls_afk[sid_a])
		StationRules.step(st_afk, inps_afk, 1.0 / 60.0)
		afk_ticks += 1
	var afk_ok: bool = st_afk["phase"] == "over" and int(st_afk["escaped"]) == 4
	_check("12 格選點全候選點零卡死＋監管掛機時 4 名破陣者 Bot 成功 4 跑撤離", grid_all_ok and afk_ok,
		"grid=%s(%s) phase=%s mach=%d esc=%d t=%.1fs" % [str(grid_all_ok), grid_bad, str(st_afk["phase"]), int(st_afk["machines_done"]), int(st_afk["escaped"]), float(st_afk["time"])])

	# ===== 監管輔助特質（瞬閃／虛空傳送）與破陣者天賦系統（36/39/129/123 + 小天賦）＋回放動畫資料完整驗證 =====
	# T1) 瞬閃（Blink）：開場 60s CD、穿牆安全落點、不越界、不進未啟用地下室、CD 120s
	var st_bl := StationRules.create_match({"seed": 50, "hunter_trait": "blink", "basement": "se"})
	_park_others(st_bl, "S1")
	var r_bl := StationRules.regulator_of(st_bl)
	var bl_init_cd: bool = absf(float(r_bl["trait_cd"]) - 60.0) < 0.01
	r_bl["trait_cd"] = 0.0
	r_bl["x"] = 20.0; r_bl["y"] = 16.5; r_bl["facing"] = 0.0 # 面向中場高牆 '#' (21,16)
	StationRules.step(st_bl, {"R": {"trait": true, "aim": 0.0}}, 1.0 / 60.0)
	var bl_cross_ok: bool = float(r_bl["x"]) > 22.0 and StationRules.can_stand_state(st_bl, float(r_bl["x"]), float(r_bl["y"]), float(StationRules.CONFIG["radius"])) and absf(float(r_bl["trait_cd"]) - 120.0) < 0.1
	# 邊界與未啟用 NW 地下室防護
	var bl_oob = StationTalents.find_blink_landing(st_bl, 1.5, 1.5, PI, 4.2, 0.20)
	var bl_base_ok := true
	if bl_oob != null:
		var bv: Vector2 = bl_oob
		if bv.x < 1.0 or bv.y < 1.0 or StationTalents.is_in_sealed_basement(st_bl, bv.x, bv.y):
			bl_base_ok = false
	_check("輔助特質【瞬閃】：開場60s/CD120s＋安全穿高牆不穿模＋邊界與未啟用地下室防護",
		bl_init_cd and bl_cross_ok and bl_base_ok,
		"init=%s cross=%s x=%.2f cd=%.1f oob_ok=%s" % [str(bl_init_cd), str(bl_cross_ok), float(r_bl["x"]), float(r_bl["trait_cd"]), str(bl_base_ok)])

	# T2) 虛空傳送（Teleport）：開場 50s CD、1.6s 雙端預警、抵達合法格＋100s CD、被震暈自動中斷並設 15s CD
	var st_tp := StationRules.create_match({"seed": 51, "hunter_trait": "teleport", "basement": "nw"})
	_park_others(st_tp, "S1")
	var r_tp := StationRules.regulator_of(st_tp)
	var tp_init_cd: bool = absf(float(r_tp["trait_cd"]) - 50.0) < 0.01
	r_tp["trait_cd"] = 0.0
	var m_tp: Dictionary = st_tp["machines"][4] # 遠處封印石
	StationRules.step(st_tp, {"R": {"trait": true, "trait_target_id": str(m_tp["id"])}}, 1.0 / 60.0)
	var tp_casting: bool = r_tp["action"] != null and str(r_tp["action"]["type"]) == "cast_teleport" and st_tp["teleports"].size() == 1
	_run(st_tp, {}, 1.7)
	var tp_done: bool = StationRules._dist(float(r_tp["x"]), float(r_tp["y"]), float(m_tp["x"]), float(m_tp["y"])) <= 2.2 and StationRules.can_stand_state(st_tp, float(r_tp["x"]), float(r_tp["y"]), float(StationRules.CONFIG["radius"])) and float(r_tp["trait_cd"]) > 98.0
	# 被震暈打斷
	r_tp["trait_cd"] = 0.0
	StationRules.step(st_tp, {"R": {"trait": true, "trait_target_id": str(st_tp["machines"][0]["id"])}}, 1.0 / 60.0)
	r_tp["stun_t"] = 1.0
	StationRules.step(st_tp, {}, 1.0 / 60.0)
	var tp_cancel_ok: bool = r_tp["action"] == null and st_tp["teleports"].is_empty() and absf(float(r_tp["trait_cd"]) - 15.0) < 0.2
	_check("輔助特質【虛空傳送】：開場45s/1.6s雙端預警/CD100s/落點合法＋震暈中斷退CD至15s",
		tp_init_cd and tp_casting and tp_done and tp_cancel_ok,
		"init=%s cast=%s done=%s cancel=%s" % [str(tp_init_cd), str(tp_casting), str(tp_done), str(tp_cancel_ok)])

	# T3) 大心臟【迴光返照】＋搏命【化險為夷】＋雙彈【膝跳反射】＋飛輪【飛輪效應】＋小天賦數值
	var st_tl := StationRules.create_match({"seed": 52, "survivor_talents": ["36", "39", "129", "123"], "survivor_roles": ["base_runner", "base_runner", "base_runner", "base_runner"]})
	var r_tl := StationRules.regulator_of(st_tl)
	var s1_tl := StationRules.get_player(st_tl, "S1") # 36: last_spark + oath_guard + slow_chair
	var s2_tl := StationRules.get_player(st_tl, "S2") # 39: last_spark + wind_vault + heavy_slam + soft_step
	var s3_tl := StationRules.get_player(st_tl, "S3") # 129: phase_step + wind_vault + iron_will
	var s4_tl := StationRules.get_player(st_tl, "S4") # 123: phase_step + last_spark
	# 搏命測試：S1 救下 S2 → 雙方 20s 護盾 → S2 吃刀不倒地 → 20s 後結算倒地
	var ch_tl: Dictionary = st_tl["chairs"][0]
	s2_tl["state"] = "chaired"; s2_tl["chair_id"] = ch_tl["id"]; s2_tl["x"] = ch_tl["x"]; s2_tl["y"] = ch_tl["y"]; ch_tl["occupant"] = "S2"
	s1_tl["x"] = float(ch_tl["x"]) + 0.8; s1_tl["y"] = float(ch_tl["y"])
	_run(st_tl, {"S1": {"interact": true}}, 1.35)
	var og_on: bool = float(s1_tl["oath_guard_t"]) > 18.0 and float(s2_tl["oath_guard_t"]) > 18.0
	s2_tl["invuln"] = 0.0
	StationRoles.apply_damage(st_tl, r_tl, s2_tl, 1.0, "basic_attack", {"give_boost": false})
	var og_no_down: bool = str(s2_tl["state"]) == "injured" and float(s2_tl["oath_pending_dmg"]) >= 0.99
	_run(st_tl, {}, 20.5)
	var og_settled: bool = str(s2_tl["state"]) == "downed"
	# 大心臟測試：S2 倒地、S4 受傷，解封第 5 台後 S2→受傷、S4→健康＋5s 疾速！
	s4_tl["state"] = "injured"; s4_tl["hp"] = 1.0
	for mi_t in range(4):
		st_tl["machines"][mi_t]["done"] = true
	st_tl["machines_done"] = 4
	var m5_t: Dictionary = st_tl["machines"][4]
	m5_t["progress"] = float(st_tl["config"]["machine_decode_time"]) - 0.1
	s1_tl["x"] = float(m5_t["x"]) + 0.8; s1_tl["y"] = float(m5_t["y"])
	_run(st_tl, {"S1": {"interact": true}}, 0.5)
	var bt_ok: bool = str(s2_tl["state"]) == "injured" and str(s4_tl["state"]) == "healthy" and float(s4_tl["talent_boost_t"]) > 3.0
	# 飛輪測試：S3 按 C 衝刺獲得 0.4s 免傷
	s3_tl["phase_cd"] = 0.0; s3_tl["invuln"] = 0.0
	StationRules.step(st_tl, {"S3": {"talent": true, "move_x": 1.0, "move_y": 0.0}}, 1.0 / 60.0)
	var ph_ok: bool = float(s3_tl["phase_dash_t"]) > 0.30 and float(s3_tl["invuln"]) > 0.30 and float(s3_tl["phase_cd"]) > 119.0
	# 小天賦測試：S1 假寐(0.91x 拘束速)
	var ch_t2: Dictionary = st_tl["chairs"][1]
	s1_tl["state"] = "chaired"; s1_tl["chair_time"] = 0.0; s1_tl["chair_id"] = ch_t2["id"]; ch_t2["occupant"] = "S1"
	_run(st_tl, {}, 10.0)
	var slow_ch_ok: bool = float(s1_tl["chair_time"]) < 9.3 and float(s1_tl["chair_time"]) > 8.8
	# 雙彈測試：S2 翻窗觸發 3s 加速且窗 CD 40s、板 CD 獨立
	StationTalents.trigger_wind_vault(st_tl, s2_tl, true)
	var wv_ok: bool = float(s2_tl["vault_win_cd"]) > 39.0 and float(s2_tl["vault_pal_cd"]) <= 0.01 and float(s2_tl["talent_boost_t"]) > 2.5
	_check("天賦系統：大心臟＋搏命(20s延遲結算)＋雙彈(獨立CD)＋飛輪(0.4s免傷)＋假寐(-9%)",
		og_on and og_no_down and og_settled and bt_ok and ph_ok and slow_ch_ok and wv_ok,
		"og=%s/%s/%s bt=%s ph=%s slow=%s(%.2f) wv=%s" % [str(og_on), str(og_no_down), str(og_settled), str(bt_ok), str(ph_ok), str(slow_ch_ok), float(s1_tl["chair_time"]), str(wv_ok)])

	# T4) 回放系統動畫資料保真：確認 sample() 記錄 action.progress/duration、彈道/烈波/爆波/傳送
	var rep_chk := ReplayIO.new()
	st_tp["projectiles"].append({"x": 10.0, "y": 10.0, "vx": 5.0, "vy": 0.0, "radius": 0.7})
	st_tp["zone_waves"].append({"x": 12.0, "y": 12.0, "radius": 2.9, "tier2": true, "telegraph": 0.4})
	st_tp["teleports"].append({"ox": 1.0, "oy": 1.0, "dx": 2.0, "dy": 2.0, "t_left": 1.0, "t_max": 1.6})
	rep_chk.begin(st_tp, "regulator", "normal", true, 0)
	var rf0: Dictionary = rep_chk._frames[0]
	var rep_fx_ok: bool = (rf0["pj"] as Array).size() == 1 and (rf0["zw"] as Array).size() == 1 and (rf0["tp"] as Array).size() == 1 and rf0["p"][0].has("ap") and rf0["p"][0].has("ad")
	_check("回放動畫資料保真：完整紀錄 action 進度與彈道/烈波/爆波/傳送等場域技能實體", rep_fx_ok, str(rf0.keys()))

	# 新角 Bot 完整對局（風羽行者＋賢者＋活屍＋磐岩衛士 vs 三頭犬）與 BO1 Bot 完整對局
	var sim_new := StationRules.create_match({"seed": 202, "hunter_role": "cerberus", "survivor_roles": ["gale_feather", "sage", "revenant", "rockwall_guardian"]})
	var ctrls_new := StationBots.create_controllers("normal")
	var ticks_new := 0
	while sim_new["phase"] == "playing" and ticks_new < 60 * 610 + 10:
		StationBots.step_match(sim_new, ctrls_new, 1.0 / 60.0)
		ticks_new += 1
	_check("新角 Bot 完整對局（風羽行者＋賢者＋活屍＋磐岩衛士 vs 三頭犬）正常結束", sim_new["phase"] == "over",
		"phase=%s t=%.1f res=%s reason=%s mach=%d esc=%d elim=%d" % [str(sim_new["phase"]), float(sim_new["time"]), str(sim_new["result"]), str(sim_new["reason"]), int(sim_new["machines_done"]), int(sim_new["escaped"]), int(sim_new["eliminated"])])
	print("[test_v2] New-role bot sim result=%s reason=%s time=%.1fs machines=%d esc=%d elim=%d hits=%d chairs=%d rescues=%d" % [
		str(sim_new["result"]), str(sim_new["reason"]), float(sim_new["time"]),
		int(sim_new["machines_done"]), int(sim_new["escaped"]), int(sim_new["eliminated"]),
		int(sim_new["stats"]["hits"]), int(sim_new["stats"]["chairs"]), int(sim_new["stats"]["rescues"])
	])
	var sim_bo := StationRules.create_match({"seed": 303, "bo1": true, "hunter_role": "wave_warden", "survivor_roles": ["sage", "gale_feather", "knight", "revenant"]})
	var ctrls_bo := StationBots.create_controllers("normal")
	var ticks_bo := 0
	while sim_bo["phase"] == "playing" and ticks_bo < 60 * 610 + 10:
		StationBots.step_match(sim_bo, ctrls_bo, 1.0 / 60.0)
		ticks_bo += 1
	_check("BO1 禁選 Bot 完整對局正常結束", sim_bo["phase"] == "over",
		"phase=%s t=%.1f res=%s bans=%s/%s" % [str(sim_bo["phase"]), float(sim_bo["time"]), str(sim_bo["result"]), str(sim_bo["bo1"]["hunter_bans"]), str(sim_bo["bo1"]["survivor_bans"])])

	# 完整 Bot 對局煙霧測試（驗證不卡死、數值自洽）
	var sim := StationRules.create_match({"seed": 101})
	var ctrls := StationBots.create_controllers("normal")
	var max_ticks := 60 * 600 + 10
	var ticks := 0
	while sim["phase"] == "playing" and ticks < max_ticks:
		StationBots.step_match(sim, ctrls, 1.0 / 60.0)
		ticks += 1
	_check("Bot 完整對局正常結束", sim["phase"] == "over", "phase=%s t=%.1f" % [sim["phase"], float(sim["time"])])
	print("[test_v2] Bot sim result=%s reason=%s time=%.1fs machines=%d esc=%d elim=%d hits=%d shocks=%d chairs=%d rescues=%d pallets=%d stuns=%d" % [
		str(sim["result"]), str(sim["reason"]), float(sim["time"]),
		int(sim["machines_done"]), int(sim["escaped"]), int(sim["eliminated"]),
		int(sim["stats"]["hits"]), int(sim["stats"]["terror_shocks"]),
		int(sim["stats"]["chairs"]), int(sim["stats"]["rescues"]),
		int(sim["stats"]["pallets_dropped"]), int(sim["stats"]["pallet_stuns"])
	])
	print("[test_v2] pass=%d fail=%d" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
