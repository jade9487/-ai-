class_name StationBots
extends RefCounted
## 封界競技 v0.4.0｜職業級戰術 AI（加權尋路＋真正翻窗踩板＋對角拉線切角＋守椅攔截＋大房繞點牽制）
## - 採用 Dial 桶式加權最短路徑（O(V) 零排序開銷）：
##     裁決者：空地=1、翻窗=7（1.6s 真實成本）、踩板=9（2.0s 真實成本）→ 安全板果斷踩、危險板聰明繞、大房窗直接翻！
##     破陣者：空地=1、翻窗=3（0.65s）、翻板=4（0.75s）→ 追擊主動借板窗牽制！
## - 視線拉直（String-Pulling）：無障礙時直接對角線切進，徹底消滅僵硬階梯走位！

static func create_controllers(difficulty: String = "normal", opts: Dictionary = {}) -> Dictionary:
	var cfg := _diff_cfg(difficulty)
	var paused_list: Array = opts.get("paused_ids", [])
	var h_tier_ai: String = str(opts.get("hunter_tier", "pro" if difficulty == "hard" else "standard"))
	var s_tier_ai: String = str(opts.get("survivor_tier", "pro" if difficulty == "hard" else "standard"))
	var out := {}
	out["R"] = _make_reg_bot(cfg, "R" in paused_list, h_tier_ai)
	for i in range(4):
		var sid := "S%d" % (i + 1)
		out[sid] = _make_surv_bot(sid, cfg, bool(opts.get("survivor_passive", false)), sid in paused_list, s_tier_ai)
	return out

static func _diff_cfg(d: String) -> Dictionary:
	match d:
		"easy":
			return {"chase_vision": 18.0, "attack_dist": 1.50, "lead_k": 0.15, "camp_radius": 7.5}
		"hard":
			return {"chase_vision": 34.0, "attack_dist": 1.72, "lead_k": 0.36, "camp_radius": 10.5}
		_:
			return {"chase_vision": 26.0, "attack_dist": 1.65, "lead_k": 0.28, "camp_radius": 9.0}

static func _dist(ax: float, ay: float, bx: float, by: float) -> float:
	var dx := bx - ax
	var dy := by - ay
	return sqrt(dx * dx + dy * dy)

static func _make_reg_bot(cfg: Dictionary, paused: bool = false, ai_tier: String = "standard") -> Dictionary:
	return {
		"cfg": cfg, "paused": paused, "ai_tier": ai_tier, "patrol_idx": 0, "path": [], "path_t": 0.0, "goal": Vector2(-1, -1),
		"last_pos": Vector2(-1, -1), "last_t": -99.0, "last_id": "",
		"stall_pos": Vector2(-1, -1), "stall_origin": Vector2(-1, -1), "stall_t": 0.0, "stall_count": 0,
		"intent": "init", "camp_ang": 0.0
	}

static func _make_surv_bot(id: String, cfg: Dictionary, passive: bool, paused: bool = false, ai_tier: String = "standard") -> Dictionary:
	return {
		"id": id, "cfg": cfg, "passive": passive, "paused": paused, "ai_tier": ai_tier, "target_m": "", "path": [], "path_t": 0.0,
		"goal": Vector2(-1, -1), "flee_until": -99.0, "flee_goal": Vector2(-1, -1), "flee_goal_until": -99.0,
		"bait_start_t": -99.0, "prime_start_t": -99.0, "rescue_commit": false,
		"stall_pos": Vector2(-1, -1), "stall_origin": Vector2(-1, -1), "stall_t": 0.0, "stall_count": 0,
		"intent": "init"
	}

static var _dist_buf := PackedInt32Array()
static var _parent_buf := PackedInt32Array()
static var _base_grid := PackedByteArray() # 0=solid, 1=open, 2=window, 3=pallet
static var _cost_grid := PackedByteArray()
static var _edge_h_blocked := PackedByteArray() # (x,y)→(x+1,y) 兩格中心之間被 3D 實體（斜木牆端點等）擋住
static var _edge_v_blocked := PackedByteArray() # (x,y)→(x,y+1)
static var _nav_grid_key := ""
static var _buckets: Array = []
const _DX := [1, -1, 0, 0]
const _DY := [0, 0, 1, -1]

static func _nav_size(state: Dictionary) -> Vector2i:
	var map: Dictionary = state.get("match_map", {})
	return Vector2i(int(map.get("width", StationRules.W)), int(map.get("height", StationRules.H)))

static func _map_nav_key(state: Dictionary, size: Vector2i) -> String:
	var map: Dictionary = state.get("match_map", {})
	return "%s:%dx%d" % [str(map.get("id", "legacy")), size.x, size.y]

static func _ensure_nav_grid(state: Dictionary) -> void:
	var size := _nav_size(state)
	var w := size.x
	var h := size.y
	var total := w * h
	var key := _map_nav_key(state, size)
	if _nav_grid_key == key and _base_grid.size() == total:
		return
	_nav_grid_key = key
	StationRules.ensure_map()
	_base_grid.resize(total)
	_cost_grid.resize(total)
	_dist_buf.resize(total)
	_parent_buf.resize(total)
	_buckets.clear()
	for _bi in range(20):
		_buckets.append([])
	var r_nav: float = float(StationRules.CONFIG["radius"])
	var custom := state.has("match_map")
	var rows: Array = state["match_map"]["rows"] if custom else StationRules.MAP_ROWS
	for ty in range(h):
		var row: String = rows[ty]
		for tx in range(w):
			var c: String = row[tx]
			var v := 1
			if StationRules.is_wall_char(c) or c == "M" or c == "C" or c == "B" or c == "G":
				v = 0
			elif c == "W":
				v = 2
			elif c == "P":
				v = 3
			elif not custom and not StationRules.can_stand(float(tx) + 0.5, float(ty) + 0.5, r_nav):
				# 3D 實體物件（巨石／枯樹／斜角殘垣／草堆／長桌）同步標為不可通行，Bot 尋路自動繞行不卡死！
				v = 0
			_base_grid[ty * w + tx] = v
	# 邊阻擋預計算（僅舊地圖 3D 實體）：斜木牆／巨石端點可能只侵入相鄰兩格中心的連線，而兩格中心各自可站。
	# 若不檢查「格到格」邊，Dijkstra 會規劃出穿過牆端點的路徑 → Bot 頂牆卡住來回抽搐。
	_edge_h_blocked.resize(total)
	_edge_v_blocked.resize(total)
	_edge_h_blocked.fill(0)
	_edge_v_blocked.fill(0)
	if not custom:
		for ty in range(h):
			for tx in range(w):
				var eidx := ty * w + tx
				if _base_grid[eidx] != 1:
					continue
				if tx + 1 < w and _base_grid[eidx + 1] == 1 and not _edge_walkable(float(tx) + 0.5, float(ty) + 0.5, float(tx) + 1.5, float(ty) + 0.5, r_nav):
					_edge_h_blocked[eidx] = 1
				if ty + 1 < h and _base_grid[eidx + w] == 1 and not _edge_walkable(float(tx) + 0.5, float(ty) + 0.5, float(tx) + 0.5, float(ty) + 1.5, r_nav):
					_edge_v_blocked[eidx] = 1

# 取樣兩格中心連線是否全段可站（角色實際半徑；步長 0.10 格）
static func _edge_walkable(x1: float, y1: float, x2: float, y2: float, r: float) -> bool:
	for i in range(1, 10):
		var t: float = float(i) / 10.0
		if not StationRules.can_stand(lerpf(x1, x2, t), lerpf(y1, y2, t), r):
			return false
	return true

# 檢查兩點之間是否可直接對角線直線行走（不撞牆／板／窗／物件），用於 String-Pulling 切角！
static func _walk_los_clear(state: Dictionary, x1: float, y1: float, x2: float, y2: float) -> bool:
	var dx: float = x2 - x1
	var dy: float = y2 - y1
	var d: float = sqrt(dx * dx + dy * dy)
	if d < 0.20:
		return true
	# 步長必須 <= 0.16 格，絕不能跨過 0.15 格厚的薄牆造成 Bot 誤判可直穿而撞牆卡死！
	var steps: int = maxi(2, int(ceil(d / 0.16)))
	var r_los: float = float(StationRules.CONFIG["radius"]) + 0.08
	for i in range(1, steps + 1):
		var t: float = float(i) / float(steps)
		if not StationRules.can_stand_state(state, x1 + dx * t, y1 + dy * t, r_los):
			return false
	return true

# 計算單格移動代價（<=0 代表不可通行；>0 代表加權成本，支援翻窗／踩板時間成本權衡！）
static func _tile_cost(state: Dictionary, tx: int, ty: int, win_cost: int, pal_cost: int, avoid_tile: Vector2i) -> int:
	if not state.has("match_map") and StationRules.is_basement_door_sealed(state, tx, ty):
		return 0
	var extra: int = 8 if (avoid_tile.x == tx and avoid_tile.y == ty) else 0
	var c := StationRules.map_tile_at(state, tx, ty)
	if c == "G":
		return (1 + extra) if StationRules._gate_open_at_state(state, tx, ty) else 0
	if StationRules.is_wall_char(c) or c == "M" or c == "C" or c == "B":
		return 0
	if c == "W":
		return (win_cost + extra) if win_cost > 0 else 0
	if c == "P":
		var pal = StationRules._pallet_at_state(state, tx, ty)
		if pal != null and pal["state"] == "dropped":
			return (pal_cost + extra) if pal_cost > 0 else 0
	return 1 + extra

# Dial 桶式加權 Dijkstra（靜態陣列零分配＋C++ memcpy 底圖，免 2,352 次 GDScript 迴圈，O(V) 超高速！）
static func _compute_weighted_path(state: Dictionary, start: Vector2i, goal: Vector2i, win_cost: int, pal_cost: int, avoid_tile: Vector2i) -> Array:
	if start == goal:
		return []
	var size := _nav_size(state)
	var w := size.x
	var h := size.y
	var bounds := Rect2i(Vector2i.ZERO, size)
	if not bounds.has_point(start) or not bounds.has_point(goal):
		return []
	# 小鎮的互動目標由 _nav_step 改找鄰格；不得把實牆當作可到達終點。
	if state.has("match_map") and _tile_cost(state, goal.x, goal.y, win_cost, pal_cost, avoid_tile) <= 0:
		return []
	_ensure_nav_grid(state)
	# C++ 層一次性複製 _base_grid（0=實牆, 1=空地, 2=窗, 3=板）
	_cost_grid = _base_grid.duplicate()
	if not state.has("match_map"):
		var ab: String = str(state.get("active_basement", "nw"))
		if ab != "nw":
			_cost_grid[6 * w + 7] = 0
		if ab != "se":
			_cost_grid[35 * w + 48] = 0
	for pal in state["pallets"]:
		if pal["state"] == "dropped":
			_cost_grid[int(pal["ty"]) * w + int(pal["tx"])] = 4 # 4=已放倒木板
	for gt in state["gates"]:
		if bool(gt.get("open", false)):
			_cost_grid[int(gt["ty"]) * w + int(gt["tx"])] = 1 # 已開啟傳送陣陣眼可步入撤離
	var av_idx := -1
	if avoid_tile.x >= 0 and avoid_tile.y >= 0 and avoid_tile.x < w and avoid_tile.y < h:
		av_idx = avoid_tile.y * w + avoid_tile.x

	_dist_buf.fill(999999)
	_parent_buf.fill(-1)
	const MAX_B := 20
	for bi in range(MAX_B):
		(_buckets[bi] as Array).clear()

	var s_idx := start.y * w + start.x
	var g_idx := goal.y * w + goal.x
	_dist_buf[s_idx] = 0
	(_buckets[0] as Array).append(s_idx)

	var cur_d := 0
	var remaining := 1
	var found := false
	var max_d := mini(200, (absi(start.x - goal.x) + absi(start.y - goal.y)) * 3 + 42)
	while remaining > 0 and cur_d < max_d:
		var b_arr: Array = _buckets[cur_d % MAX_B]
		if b_arr.is_empty():
			cur_d += 1
			continue
		var cur: int = b_arr.pop_back()
		remaining -= 1
		if cur_d > _dist_buf[cur]:
			continue
		if cur == g_idx:
			found = true
			break
		var cx := cur % w
		var cy := cur / w
		for k in range(4):
			var nx: int = cx + _DX[k]
			var ny: int = cy + _DY[k]
			if nx < 0 or ny < 0 or nx >= w or ny >= h:
				continue
			var nidx := ny * w + nx
			# 格與格之間的直線被 3D 實體（斜木牆端點等）擋住 → 不可通行，改繞別格
			if k == 0 and _edge_h_blocked[cur] == 1:
				continue
			elif k == 1 and _edge_h_blocked[nidx] == 1:
				continue
			elif k == 2 and _edge_v_blocked[cur] == 1:
				continue
			elif k == 3 and _edge_v_blocked[nidx] == 1:
				continue
			var step_c := 0
			if nidx == g_idx:
				step_c = 1
			else:
				var code: int = _cost_grid[nidx]
				if code == 1 or code == 3:
					step_c = 1
				elif code == 2:
					step_c = win_cost
				elif code == 4:
					step_c = pal_cost
				else:
					continue
			if step_c <= 0:
				continue
			if nidx == av_idx:
				step_c += 8
			var nd := cur_d + step_c
			if nd < _dist_buf[nidx]:
				_dist_buf[nidx] = nd
				_parent_buf[nidx] = cur
				(_buckets[nd % MAX_B] as Array).append(nidx)
				remaining += 1
	if not found:
		return []
	var rev: Array = []
	var p := g_idx
	while p != s_idx and p != -1:
		rev.append(Vector2i(p % w, p / w))
		p = _parent_buf[p]
	rev.reverse()
	return rev

# 職業級導航步進：回傳 {"dir": Vector2, "vault_win": bool, "break_pal": bool, "vault_pal": bool}
static func _nav_step(state: Dictionary, actor: Dictionary, gx: float, gy: float, mem: Dictionary, win_cost: int, pal_cost: int, avoid_tile: Vector2i = Vector2i(-1, -1), recalc_interval: float = 0.35) -> Dictionary:
	var size := _nav_size(state)
	var map_key := _map_nav_key(state, size)
	if str(mem.get("nav_map_key", "")) != map_key:
		mem["nav_map_key"] = map_key
		mem["path"] = []
		mem["path_t"] = 0.0
		mem["pull_t"] = -99.0
		mem["pull_pt"] = Vector2(-1, -1)
	var sx: float = float(actor["x"])
	var sy: float = float(actor["y"])
	var is_reg: bool = (str(actor.get("role", "")) == "regulator")
	var stx := clampi(int(floor(sx)), 0, size.x - 1)
	var sty := clampi(int(floor(sy)), 0, size.y - 1)
	# 若因薄牆貼邊讓起點落在牆格的空隙緣內，先切往「同側無牆阻隔」的最近可通行鄰格避免尋路卡牆角！
	var start_is_open: bool = _tile_cost(state, stx, sty, 0, 0, Vector2i(-1, -1)) > 0
	if not start_is_open:
		var best_s := Vector2i(stx, sty)
		var bd_s := 9999.0
		var r_esc: float = float(StationRules.CONFIG["radius"])
		for off_s in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]:
			var nsx: int = stx + off_s.x
			var nsy: int = sty + off_s.y
			if _tile_cost(state, nsx, nsy, 0, 0, Vector2i(-1, -1)) > 0:
				var ncx := float(nsx) + 0.5
				var ncy := float(nsy) + 0.5
				# 以精準角色半徑檢查起點→鄰格中心 3 點不穿薄牆，確保只往同側空地脫離！
				if StationRules.can_stand_state(state, lerpf(sx, ncx, 0.35), lerpf(sy, ncy, 0.35), r_esc) \
					and StationRules.can_stand_state(state, lerpf(sx, ncx, 0.70), lerpf(sy, ncy, 0.70), r_esc) \
					and StationRules.can_stand_state(state, ncx, ncy, r_esc):
					var dds := _dist(ncx, ncy, sx, sy)
					if dds < bd_s:
						bd_s = dds
						best_s = Vector2i(nsx, nsy)
		if best_s != Vector2i(stx, sty):
			# 只將尋路起點格切到同側最近可走鄰格，絕不早退反推回去造成跨格無限震盪！
			stx = best_s.x
			sty = best_s.y
			start_is_open = true
	var gtx := clampi(int(floor(gx)), 0, size.x - 1)
	var gty := clampi(int(floor(gy)), 0, size.y - 1)

	# 若目標本身是不可站立物件（機台／門／椅），找離起點最近的可站鄰格
	if _tile_cost(state, gtx, gty, 0, 0, Vector2i(-1, -1)) <= 0:
		var best := Vector2i(gtx, gty)
		var bd := 9999.0
		# 薄牆（#／=／矮墩 o）與窗 W 只有格子中央約 ±0.08 是實體：若目標（倒地者／物件）實際落在牆格內側空隙，
		# 必須挑「靠目標實體位置那一側」的可站鄰格，否則會挑到與起點同格的自己這側 → 被視為已抵達而永遠朝牆推！
		var goal_ch: String = StationRules.map_tile_at(state, gtx, gty)
		var goal_slim: bool = StationRules.is_wall_char(goal_ch) or goal_ch == "W"
		for off in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var nx: int = gtx + off.x
			var ny: int = gty + off.y
			if _tile_cost(state, nx, ny, 0, 0, avoid_tile) > 0:
				var dd := _dist(float(nx) + 0.5, float(ny) + 0.5, gx, gy) if goal_slim else _dist(float(nx) + 0.5, float(ny) + 0.5, sx, sy)
				if dd < bd:
					bd = dd
					best = Vector2i(nx, ny)
		if best == Vector2i(gtx, gty):
			for off2 in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var nx2: int = gtx + off2.x
				var ny2: int = gty + off2.y
				if _tile_cost(state, nx2, ny2, 0, 0, Vector2i(-1, -1)) > 0:
					best = Vector2i(nx2, ny2)
					break
		gtx = best.x
		gty = best.y

	var goal_wx := float(gtx) + 0.5
	var goal_wy := float(gty) + 0.5
	if stx == gtx and sty == gty:
		var dx0 := gx - sx
		var dy0 := gy - sy
		var d0 := sqrt(dx0 * dx0 + dy0 * dy0)
		return {"dir": Vector2(dx0 / d0, dy0 / d0) if d0 > 0.05 else Vector2.ZERO, "interact": false}

	var now := float(state["time"])
	# 1) 直線切角捷徑（Direct Diagonal Cutoff，節流 0.14s 快取避免每拍重複射線）：無障礙時直接走對角斜線！
	if avoid_tile.x < 0 and _dist(sx, sy, goal_wx, goal_wy) <= 8.5:
		var los_ok: bool = bool(mem.get("direct_los", false))
		if now >= float(mem.get("direct_los_t", -99.0)):
			los_ok = _walk_los_clear(state, sx, sy, goal_wx, goal_wy)
			mem["direct_los"] = los_ok
			mem["direct_los_t"] = now + 0.14
		if los_ok:
			var ddx := goal_wx - sx
			var ddy := goal_wy - sy
			var dl := sqrt(ddx * ddx + ddy * ddy)
			if dl > 1e-4:
				return {"dir": Vector2(ddx / dl, ddy / dl), "interact": false}

	var sp: Vector2 = mem.get("stall_pos", Vector2(sx, sy))
	var s_orig: Vector2 = mem.get("stall_origin", Vector2(sx, sy))
	if Vector2(sx, sy).distance_to(s_orig) >= 1.2:
		mem["stall_origin"] = Vector2(sx, sy)
		mem["stall_count"] = 0
		mem["avoid_prop_t"] = -99.0
	var stalled := false
	if Vector2(sx, sy).distance_to(sp) >= 0.28:
		mem["stall_pos"] = Vector2(sx, sy)
		mem["stall_t"] = now
	elif now - float(mem.get("stall_t", now)) >= 0.28:
		stalled = true
		var sc_cnt: int = int(mem.get("stall_count", 0)) + 1
		mem["stall_count"] = sc_cnt
		mem["stall_pos"] = Vector2(sx, sy)
		mem["stall_t"] = now
		var to_g0 := Vector2(goal_wx - sx, goal_wy - sy)
		var base0 := to_g0.normalized() if to_g0.length() > 0.05 else Vector2(1, 0)
		# 全 8 方位開闊度掃描脫困（徹底解決 L 形矮牆內角左右皆碰壁而卡死的問題！）
		var best_esc := Vector2(-base0.y, base0.x)
		var best_esc_sc := -999.0
		var r_esc: float = float(state["config"]["radius"]) + 0.06
		for k8 in range(8):
			var ang8: float = float(k8) * (TAU / 8.0)
			var dir8 := Vector2(cos(ang8), sin(ang8))
			var clr8 := 0.0
			# 近場取樣 0.10 / 0.22 不可省：3D 實體（斜木牆、巨石、草堆）的細長端點可能落在 0.22~0.40 之間，
			# 只從 0.40 起跳會把「眼前 0.10 就撞牆、0.40 已跳過牆端」的方向誤判為暢通，脫困時永久頂牆來回抽搐。
			for sd8 in [0.10, 0.22, 0.40, 0.85, 1.35, 1.90]:
				if StationRules.can_stand_state(state, sx + dir8.x * sd8, sy + dir8.y * sd8, r_esc):
					clr8 += 1.0
				else:
					break
			# 優先開闊方向，其次避開正前方剛撞上的方向
			var sc8 := clr8 * 3.0 - maxf(0.0, dir8.dot(base0)) * 1.4
			if sc8 > best_esc_sc:
				best_esc_sc = sc8
				best_esc = dir8
		mem["unstuck_until"] = now + (0.95 if sc_cnt >= 2 else 0.65)
		mem["unstuck_dir"] = best_esc
		# 連卡 2 次：標記前方鄰格為短期黑名單並強制重規劃，徹底消滅在草堆／殘垣邊來回震盪！
		if sc_cnt >= 2:
			var blk_t := Vector2i(clampi(int(floor(sx + base0.x * 0.75)), 0, size.x - 1), clampi(int(floor(sy + base0.y * 0.75)), 0, size.y - 1))
			mem["avoid_prop_tile"] = blk_t
			mem["avoid_prop_t"] = now + 3.5
			mem["flee_goal"] = Vector2(-1, -1)
			mem["path"] = []
			mem["path_t"] = 0.0

	# 障礙脫困側滑（朝空間較開闊一側連續繞行，絕不原地乾磨或左右反覆翻跳！）
	if now < float(mem.get("unstuck_until", -99.0)):
		var udir: Vector2 = mem.get("unstuck_dir", Vector2(1, 0))
		if udir.length() > 0.05:
			return {"dir": udir.normalized(), "interact": false}

	var eff_avoid := avoid_tile
	if eff_avoid.x < 0 and now < float(mem.get("avoid_prop_t", -99.0)):
		eff_avoid = mem.get("avoid_prop_tile", Vector2i(-1, -1))

	var prev_g: Vector2 = mem.get("goal", Vector2(-1, -1))
	var path: Array = mem.get("path", [])
	var off_track := false
	if not path.is_empty():
		var wp0: Vector2i = path[0]
		if absi(wp0.x - stx) + absi(wp0.y - sty) > 4:
			off_track = true

	var eff_int: float = maxf(recalc_interval, 0.55)
	var need_recalc: bool = off_track or stalled or (now >= float(mem.get("path_t", 0.0))) or (not path.is_empty() and prev_g.distance_to(Vector2(gtx, gty)) > 2.8)
	if need_recalc:
		var use_avoid := eff_avoid if (stalled or eff_avoid.x >= 0) else Vector2i(-1, -1)
		path = _compute_weighted_path(state, Vector2i(stx, sty), Vector2i(gtx, gty), win_cost, pal_cost, use_avoid)
		mem["path"] = path
		mem["goal"] = Vector2(gtx, gty)
		mem["path_t"] = now + eff_int
		mem["pull_t"] = -99.0
		mem["pull_pt"] = Vector2(-1.0, -1.0)

	# 移除已抵達的路徑點（注意：窗／放倒板在抵達前由互動觸發跨越，不會被誤彈）
	while path.size() > 0:
		var wp: Vector2i = path[0]
		var wc := StationRules.map_tile_at(state, wp.x, wp.y)
		var is_win := (wc == "W")
		var is_dr_pal := false
		if wc == "P":
			var pal = StationRules._pallet_at_state(state, wp.x, wp.y)
			if pal != null and pal["state"] == "dropped":
				is_dr_pal = true
		var wx := float(wp.x) + 0.5
		var wy := float(wp.y) + 0.5
		var d_wp := _dist(sx, sy, wx, wy)

		# 若下一步是「跨越口 W」→ 走到窗邊直接按 E 翻窗！
		if is_win:
			if d_wp <= 1.38:
				var win_hit = StationRules.find_window_near(state, actor)
				if win_hit != null and int(win_hit["tx"]) == wp.x and int(win_hit["ty"]) == wp.y:
					var dv := Vector2(wx - sx, wy - sy).normalized()
					return {"dir": dv, "interact": true}
			var dvw := Vector2(wx - sx, wy - sy)
			return {"dir": dvw.normalized() if dvw.length() > 1e-4 else Vector2.ZERO, "interact": false}

		# 若下一步是「放倒封鎖板 P」→ 裁決者直接踩碎、破陣者直接快速翻板！
		if is_dr_pal:
			if d_wp <= 1.45:
				var pal_hit = StationRules.find_pallet_near(state, actor, "dropped")
				if pal_hit != null and int(pal_hit["tx"]) == wp.x and int(pal_hit["ty"]) == wp.y:
					var dp := Vector2(wx - sx, wy - sy).normalized()
					return {"dir": dp if not is_reg else Vector2.ZERO, "interact": true}
			var dvp := Vector2(wx - sx, wy - sy)
			return {"dir": dvp.normalized() if dvp.length() > 1e-4 else Vector2.ZERO, "interact": false}

		if d_wp < 0.32:
			path.remove_at(0)
			continue
		if path.size() >= 2:
			var wp_n: Vector2i = path[1]
			var nc_n := StationRules.map_tile_at(state, wp_n.x, wp_n.y)
			if nc_n != "W" and nc_n != "P":
				var d_next := _dist(sx, sy, float(wp_n.x) + 0.5, float(wp_n.y) + 0.5)
				if d_next < d_wp and _walk_los_clear(state, sx, sy, float(wp_n.x) + 0.5, float(wp_n.y) + 0.5):
					path.remove_at(0)
					continue

		# 2) 路徑拉直（String-Pulling，0.18s 快取）：跳看前方第 3／第 1 格，無障礙直接對角切（不破壞 path[0]！）
		var best_target := Vector2(wx, wy)
		if now >= float(mem.get("pull_t", -99.0)):
			mem["pull_t"] = now + 0.18
			mem["pull_pt"] = Vector2(-1.0, -1.0)
			for li in [mini(path.size() - 1, 3), mini(path.size() - 1, 1)]:
				if li <= 0:
					continue
				var has_special := false
				for si in range(0, li + 1):
					var swp: Vector2i = path[si]
					var sc := StationRules.map_tile_at(state, swp.x, swp.y)
					if sc == "W":
						has_special = true; break
					if sc == "P":
						var spal = StationRules._pallet_at_state(state, swp.x, swp.y)
						if spal != null and spal["state"] == "dropped":
							has_special = true; break
				if has_special:
					continue
				var lwp: Vector2i = path[li]
				var lwx := float(lwp.x) + 0.5
				var lwy := float(lwp.y) + 0.5
				if _walk_los_clear(state, sx, sy, lwx, lwy):
					mem["pull_pt"] = Vector2(lwx, lwy)
					break
		var cached_pt: Vector2 = mem.get("pull_pt", Vector2(-1.0, -1.0))
		if cached_pt.x > 0.0:
			if _dist(sx, sy, cached_pt.x, cached_pt.y) < 0.35:
				mem["pull_pt"] = Vector2(-1.0, -1.0)
				mem["pull_t"] = -99.0
			else:
				best_target = cached_pt

		# 若仍走單格且面臨 90° 門洞轉角（僅限本格為空地時），輕微對齊本格中線防擦撞門框
		if start_is_open and best_target == Vector2(wx, wy):
			if wp.x != stx and absf(sy - (float(sty) + 0.5)) > 0.22:
				best_target = Vector2(float(stx) + 0.5 + signf(float(wp.x - stx)) * 0.38, float(sty) + 0.5)
			elif wp.y != sty and absf(sx - (float(stx) + 0.5)) > 0.22:
				best_target = Vector2(float(stx) + 0.5, float(sty) + 0.5 + signf(float(wp.y - sty)) * 0.38)

		var dx2 := best_target.x - sx
		var dy2 := best_target.y - sy
		var l2 := sqrt(dx2 * dx2 + dy2 * dy2)
		return {"dir": Vector2(dx2 / l2, dy2 / l2) if l2 > 1e-4 else Vector2.ZERO, "interact": false}

	var cx_d := (float(stx) + 0.5) - sx
	var cy_d := (float(sty) + 0.5) - sy
	var cl := sqrt(cx_d * cx_d + cy_d * cy_d)
	return {"dir": Vector2(cx_d / cl, cy_d / cl) if cl > 0.14 else Vector2.ZERO, "interact": false}

static func _best_perp_sign(state: Dictionary, sx: float, sy: float, base_dir: Vector2, prev_sign: float) -> float:
	var r_chk: float = float(StationRules.CONFIG["radius"])
	var p_pos := Vector2(-base_dir.y, base_dir.x)
	var score_pos := 0.0
	var score_neg := 0.0
	for step_d in [0.55, 1.1, 1.65, 2.2]:
		if StationRules.can_stand_state(state, sx + p_pos.x * step_d, sy + p_pos.y * step_d, r_chk):
			score_pos += 1.0
		else:
			break
	for step_d in [0.55, 1.1, 1.65, 2.2]:
		if StationRules.can_stand_state(state, sx - p_pos.x * step_d, sy - p_pos.y * step_d, r_chk):
			score_neg += 1.0
		else:
			break
	if absf(score_pos - score_neg) > 0.5:
		return 1.0 if score_pos > score_neg else -1.0
	return -prev_sign if prev_sign != 0.0 else 1.0
static func _bfs_step_dir(state: Dictionary, sx: float, sy: float, gx: float, gy: float, mem: Dictionary, allow_dropped_pallet: bool = false, avoid_tile: Vector2i = Vector2i(-1, -1)) -> Vector2:
	var dummy := {"x": sx, "y": sy, "role": "regulator" if allow_dropped_pallet else "survivor"}
	var res := _nav_step(state, dummy, gx, gy, mem, 0, 9 if allow_dropped_pallet else 0, avoid_tile, 0.45)
	return res["dir"]

# =====================================================================
# 職業級裁決者 Bot（真翻窗、聰明踩/繞板、速度提前量切角、守椅攔截、精準技能連招）
# =====================================================================
static func step_regulator(state: Dictionary, mem: Dictionary) -> Dictionary:
	var reg: Dictionary = StationRules.regulator_of(state)
	var cfg: Dictionary = mem["cfg"]
	if float(reg["recovery"]) > 0.0 or reg["action"] != null:
		return {}

	var rx := float(reg["x"])
	var ry := float(reg["y"])
	var h_cid: String = str(reg.get("char_id", "wave_warden"))
	var h_tier: int = int(reg.get("presence_tier", 0))
	var now_t := float(state["time"])

	# 1) 攝縛押送中 → pro 檔優先掛【遺產機】旁椅子；standard 檔掛最近空椅！
	var is_pro_r: bool = (str(mem.get("ai_tier", "standard")) == "pro")
	if reg["carrying_id"] != null:
		var ch = _nearest_chair_legacy(state, rx, ry) if is_pro_r else _nearest_chair(state, rx, ry, false)
		if ch != null:
			var d := _dist(rx, ry, float(ch["x"]), float(ch["y"]))
			if d <= 1.05 and StationRules.has_interact_los(state, rx, ry, float(ch["x"]), float(ch["y"])):
				mem["intent"] = "chair"
				return {"interact": true}
			var avoid_b := Vector2i(-1, -1)
			for blk_s in StationRules.survivor_list(state):
				if blk_s["state"] in ["healthy", "injured"] and float(blk_s.get("invuln", 0.0)) <= 0.0:
					var db := _dist(rx, ry, float(blk_s["x"]), float(blk_s["y"]))
					if db <= 1.38 and StationRules.has_attack_los(state, rx, ry, float(blk_s["x"]), float(blk_s["y"])):
						mem["intent"] = "balloon_attack"
						return {"aim": atan2(float(blk_s["y"]) - ry, float(blk_s["x"]) - rx), "attack": true}
					if db <= 2.0:
						avoid_b = Vector2i(int(floor(float(blk_s["x"]))), int(floor(float(blk_s["y"]))))
			mem["intent"] = "carry"
			var nav_c := _nav_step(state, reg, float(ch["x"]), float(ch["y"]), mem, 0, 9, avoid_b, 0.40)
			if bool(nav_c["interact"]):
				mem["intent"] = "break_pallet"
				return {"interact": true}
			var dc_v: Vector2 = nav_c["dir"]
			return {"move_x": dc_v.x, "move_y": dc_v.y}

	# 2) 有未埋地倒地破陣者且距離合理（<= 16 格）→ pro 檔在最後兩人殘局且另一人可見時選擇【放血拚四抓】！
	var downed = _nearest_unburrowed_downed(state, rx, ry)
	var alive_stand_cnt := 0
	var other_stand_near := false
	if is_pro_r and downed != null:
		for sa in StationRules.survivor_list(state):
			if str(sa["state"]) in ["healthy", "injured"]:
				alive_stand_cnt += 1
				if _dist(rx, ry, float(sa["x"]), float(sa["y"])) <= 22.0:
					other_stand_near = true
	var slug_for_4k: bool = is_pro_r and (alive_stand_cnt == 1 and int(state.get("eliminated", 0)) >= 2 and other_stand_near)
	if downed != null and not slug_for_4k:
		var dd := _dist(rx, ry, float(downed["x"]), float(downed["y"]))
		if dd <= 1.02 and StationRules.has_interact_los(state, rx, ry, float(downed["x"]), float(downed["y"])):
			mem["intent"] = "pickup"
			return {"interact": true}
		if dd <= 16.0:
			mem["intent"] = "to_downed"
			var nav_d := _nav_step(state, reg, float(downed["x"]), float(downed["y"]), mem, 7, 9, Vector2i(-1, -1), 0.35)
			if bool(nav_d["interact"]):
				return {"interact": true}
			var dv_d: Vector2 = nav_d["dir"]
			return {"move_x": dv_d.x, "move_y": dv_d.y}

	# 3) 波紋司遠程烈波控場（必須先將視角對準該封印石／傳送陣才可施放！）
	if h_cid == "wave_warden" and h_tier >= 1 and float(reg.get("zone_wave_cd", 0.0)) <= 0.0:
		var best_zw_id := ""
		var best_zw_pt := Vector2.ZERO
		var best_zw_sc := -1.0
		for am in state["machines"]:
			if not bool(am["done"]) and int(am["workers"]) > 0:
				var sc_m := float(am["progress"]) + (15.0 if _dist(rx, ry, float(am["x"]), float(am["y"])) > 12.0 else 0.0)
				if sc_m > best_zw_sc:
					best_zw_sc = sc_m
					best_zw_id = str(am["id"])
					best_zw_pt = Vector2(float(am["x"]), float(am["y"]))
		if best_zw_id == "" and h_tier >= 2 and bool(state["gates_powered"]):
			for ag in state["gates"]:
				if not bool(ag["open"]) and float(ag["progress"]) > 0.5:
					best_zw_id = str(ag["id"])
					best_zw_pt = Vector2(float(ag["x"]), float(ag["y"]))
					break
		if best_zw_id != "":
			var aim_zw := atan2(best_zw_pt.y - ry, best_zw_pt.x - rx)
			if not StationTalents.in_hunter_view(reg, best_zw_pt.x, best_zw_pt.y):
				mem["intent"] = "aim_zone_wave"
				return {"aim": aim_zw}
			mem["intent"] = "zone_wave"
			return {"aim": aim_zw, "skill2": true, "skill2_target_id": best_zw_id}

	# 4) 取得合法視野內最佳目標（運用裁決者真正的全圖直視＋低牆氣機輪廓＋守椅優先加權！）
	var occ_ch = _nearest_chair(state, rx, ry, true)
	var target = _pick_pro_hunter_target(state, reg, occ_ch, float(cfg["chase_vision"]), mem)

	# 若正在守椅且目標跑離椅子超過邊界（加遲滯區：13 格內追、17.5 格才放棄回防，絕不 15 格邊界反覆橫跳！）
	if occ_ch != null and target != null:
		var chx := float(occ_ch["x"])
		var chy := float(occ_ch["y"])
		var dt_ch := _dist(float(target["x"]), float(target["y"]), chx, chy)
		var dr_ch := _dist(rx, ry, chx, chy)
		var has_staff := _chair_has_staff(state, str(occ_ch["id"]))
		var was_chasing_camp: bool = (str(mem.get("intent", "")) == "chase")
		var drop_r: float = 17.5 if was_chasing_camp else 13.0
		if not has_staff and dr_ch <= float(cfg["camp_radius"]) + 3.0 and dt_ch > drop_r and str(target["state"]) == "healthy":
			target = null

	if target != null:
		var tx := float(target["x"])
		var ty := float(target["y"])
		var tvx := float(target.get("vx", 0.0))
		var tvy := float(target.get("vy", 0.0))
		mem["last_pos"] = Vector2(tx, ty)
		mem["last_t"] = now_t
		mem["last_id"] = str(target["id"])

		var d3 := _dist(rx, ry, tx, ty)
		var aim := atan2(ty - ry, tx - rx)
		var t_act = target.get("action", null)
		var t_act_type: String = str(t_act.get("type", "")) if t_act is Dictionary else ""

		# 4a) 輔助特質（瞬閃 Blink：翻窗／卡牆／追擊拉近果斷交閃，絕不憋著閃現看 4 台機亮！）
		var tr_id: String = str(reg.get("trait_id", "blink"))
		var chase_elapsed: float = now_t - float(mem.get("chase_start_t", now_t))
		if float(reg.get("trait_cd", 0.0)) <= 0.0 and reg["carrying_id"] == null and reg["action"] == null and float(reg["recovery"]) <= 0.0 and float(reg["stun_t"]) <= 0.0:
			if tr_id == "blink" and not bool(target.get("on_bastion", false)):
				var b_los: int = StationRules.trace_sight(rx, ry, tx, ty)
				var vault_blink: bool = (t_act_type in ["vault_window", "vault_pallet"] and d3 <= 5.6)
				var chase_blink: bool = (d3 >= 2.2 and d3 <= 5.4 and (b_los >= StationRules.WALL_HALF or d3 >= 3.2 or chase_elapsed >= 4.0))
				if vault_blink or chase_blink:
					mem["intent"] = "trait_blink"
					return {"aim": aim, "trait": true}

		# 4a-1) 波紋司實戰連招：
		# - 爆波：二階近身(<=4.6 格)特別在救人團／雙人時直接引爆！
		# - 波動：對方翻窗／翻板／救人硬直時必中狙擊，或直線開闊中距離直接出手！
		if h_cid == "wave_warden":
			if h_tier >= 2 and d3 <= 4.5 and not bool(target.get("on_bastion", false)) and float(reg.get("burst_cd", 0.0)) <= 0.0 and float(reg.get("qi", 0.0)) >= 2.0:
				var near_cnt := 0
				for s2 in StationRules.survivor_list(state):
					if s2["state"] in ["healthy", "injured"] and _dist(rx, ry, float(s2["x"]), float(s2["y"])) <= 4.8:
						near_cnt += 1
				if near_cnt >= 2 or d3 <= 3.6:
					mem["intent"] = "burst_wave"
					return {"aim": aim, "skill3": true}
			var max_wave_d: float = 11.4 if h_tier >= 2 else 4.1
			var min_wave_d: float = 1.6 if t_act_type in ["vault_window", "vault_pallet", "rescue"] else 2.2
			if d3 >= min_wave_d and d3 <= max_wave_d and float(reg.get("wave_cd", 0.0)) <= 0.0 and float(reg.get("qi", 0.0)) >= 1.0:
				if StationRules.trace_sight(rx, ry, tx, ty) < StationRules.WALL_HIGH:
					# 預判提前量射波動（敵方翻窗／救人則直打原地）
					var lead_w: float = 0.0 if t_act_type != "" else clampf(d3 / 15.0, 0.05, 0.32)
					var w_aim := atan2((ty + tvy * lead_w) - ry, (tx + tvx * lead_w) - rx)
					mem["intent"] = "wave_shot"
					return {"aim": w_aim, "skill1": true}

		# 4b) 三頭犬實戰連招（對標噩夢：凝視自動充能 → 滑模飛掠 3/4 身位！＋合獵分頭封窗／同噬）
		elif h_cid == "cerberus":
			var heads: Array = state.get("cerberus_heads", [])
			if not heads.is_empty():
				var hd: Dictionary = heads[0]
				var dh := _dist(float(hd["x"]), float(hd["y"]), tx, ty)
				if dh <= 1.75:
					mem["intent"] = "head_sync"
					return {"aim": aim, "skill3": true}
				elif dh <= 4.0 and str(target["state"]) == "injured":
					mem["intent"] = "head_lunge"
					return {"aim": aim, "skill2": true}
			elif h_tier >= 1 and d3 <= 4.2 and float(reg.get("head_cd", 0.0)) <= 0.0 and (float(target.get("hp", 2.0)) <= 1.1 or occ_ch != null):
				# R 放分頭會使本體移速 -10%（2.42→2.18 慢於破陣者），僅在殘血截殺或守椅時才精準放頭！
				var drop_p := Vector2(tx + tvx * 0.45, ty + tvy * 0.45)
				mem["intent"] = "place_head"
				return {"aim": atan2(drop_p.y - ry, drop_p.x - rx), "skill2": true, "skill2_target_pos": drop_p}
			var need_mk: float = 1.35 if h_tier >= 2 else 2.15
			var lunge_reach: float = 5.5 if h_tier >= 2 else 4.15
			if float(reg.get("dash_cd", 0.0)) <= 0.0 and reg.get("mark_target", null) != null and float(reg.get("mark_progress", 0.0)) >= need_mk:
				var mt_id := str(reg["mark_target"])
				var mt_p := StationRules.get_player(state, mt_id)
				if not mt_p.is_empty():
					var dm := _dist(rx, ry, float(mt_p["x"]), float(mt_p["y"]))
					var mt_hp := float(mt_p.get("hp", 2.0))
					# 三頭犬普攻 1.5 傷／移速 2.42，但 Q 飛掠僅 0.5 傷卻同樣吃 3.25s 擦刀！
					# 禁止對近身滿血目標亂交 Q：僅在「0.5 收尾秒倒（hp<=0.6）」或「距 >= 3.2 格真需要位移拉近」時才按 Q！
					var worth_lunge: bool = (mt_hp <= 0.6 and dm > 1.55 and dm <= lunge_reach) or (dm >= 3.2 and dm <= lunge_reach and mt_hp >= 1.9)
					if worth_lunge:
						mem["intent"] = "cerb_lunge"
						return {"aim": atan2(float(mt_p["y"]) - ry, float(mt_p["x"]) - rx), "skill1": true}

		# 4c) 普攻（含騙刀邏輯：面對舉盾 2.0s 的騎士時，先憋刀等盾落再砍，絕不傻傻砍盾！）
		if d3 <= float(cfg["attack_dist"]) and not bool(target.get("on_bastion", false)) and StationRules.has_attack_los(state, rx, ry, tx, ty):
			if float(target.get("shield_t", 0.0)) > 0.15 and occ_ch == null and str(target["state"]) == "healthy":
				mem["intent"] = "bait_shield"
				return {"aim": aim}
			mem["intent"] = "attack"
			return {"aim": aim, "attack": true}

		# 4d) 速度提前量切角追擊（pro 檔啟用【架點繞路】更高提前量截斷出口！）
		var goal_x := tx
		var goal_y := ty
		if d3 > 2.2 and d3 < 15.0:
			var lk_eff: float = float(cfg["lead_k"]) * (1.55 if is_pro_r else 1.0)
			var lt: float = clampf(d3 / 9.0, 0.12, lk_eff)
			var lx := clampf(tx + tvx * lt, 1.5, float(_nav_size(state).x) - 1.5)
			var ly := clampf(ty + tvy * lt, 1.5, float(_nav_size(state).y) - 1.5)
			if StationRules.can_stand_state(state, lx, ly, 0.30):
				goal_x = lx; goal_y = ly
		mem["intent"] = "chase"
		var nav_ch := _nav_step(state, reg, goal_x, goal_y, mem, 7, 9, Vector2i(-1, -1), 0.25)
		if bool(nav_ch["interact"]):
			mem["intent"] = "chase_vault_break"
			return {"interact": true, "aim": aim}
		var d_ch: Vector2 = nav_ch["dir"]
		return {"move_x": d_ch.x, "move_y": d_ch.y, "aim": aim}

	# 5.5) 虛空傳送轉場（開門戰壓未開傳送陣／平時傳送最活躍遠處封印石 — 必須先轉向使目標落入視角內！）
	if str(reg.get("trait_id", "blink")) == "teleport" and float(reg.get("trait_cd", 0.0)) <= 0.0 and reg["carrying_id"] == null and reg["action"] == null and float(reg["recovery"]) <= 0.0 and float(reg["stun_t"]) <= 0.0:
		var best_tp: Dictionary = StationTalents._pick_best_teleport_target(state, reg, "", false)
		if not best_tp.is_empty():
			var tp_d := _dist(rx, ry, float(best_tp["x"]), float(best_tp["y"]))
			if (bool(state.get("gates_powered", false)) and str(best_tp["kind"]) == "gate" and tp_d >= 10.0) or (bool(best_tp.get("active", false)) and tp_d >= 16.0):
				var aim_tp := atan2(float(best_tp["y"]) - ry, float(best_tp["x"]) - rx)
				if not StationTalents.in_hunter_view(reg, float(best_tp["x"]), float(best_tp["y"])):
					mem["intent"] = "aim_teleport"
					return {"aim": aim_tp}
				mem["intent"] = "trait_teleport"
				return {"aim": aim_tp, "trait": true, "trait_target_id": str(best_tp["id"]), "require_view": true}

	# 5) 守椅攔截戰術（有人在椅上且尚未被插杖，在椅子周圍 4~6 格朝最近震鳴機台方向反攔截救人位！）
	if occ_ch != null and not _chair_has_staff(state, str(occ_ch["id"])):
		var chx2 := float(occ_ch["x"])
		var chy2 := float(occ_ch["y"])
		var dr_c2 := _dist(rx, ry, chx2, chy2)
		if dr_c2 <= 18.0:
			# 鎖定前頂佈防點 5.0s，絕不因遠處電機停手／換台就在椅子旁左右來回踱步！
			var guard_pt: Vector2 = mem.get("guard_pt", Vector2(-1, -1))
			if str(mem.get("guard_chair_id", "")) != str(occ_ch["id"]) or now_t >= float(mem.get("guard_pt_until", -99.0)) or guard_pt.x < 0.0:
				guard_pt = Vector2(chx2, chy2)
				var robs_c := StationRules.observe_for_regulator(state)
				var best_am := Vector2(28.0, 21.0)
				var best_ad := 999.0
				for am2 in robs_c.get("machines", []):
					if not bool(am2["done"]) and bool(am2.get("active", false)):
						var da2 := _dist(chx2, chy2, float(am2["x"]), float(am2["y"]))
						if da2 < best_ad:
							best_ad = da2
							best_am = Vector2(float(am2["x"]), float(am2["y"]))
				var to_am := (best_am - Vector2(chx2, chy2))
				if to_am.length() > 0.5:
					guard_pt = StationRules.Roles.find_safe_stand_pos(state, chx2 + to_am.normalized().x * 3.5, chy2 + to_am.normalized().y * 3.5, 0.30)
				mem["guard_chair_id"] = str(occ_ch["id"])
				mem["guard_pt"] = guard_pt
				mem["guard_pt_until"] = now_t + 5.0
			if _dist(rx, ry, guard_pt.x, guard_pt.y) <= 1.2:
				# 抵達前頂卡點後原地掃視四周（三頭犬同步保持凝視視野！）
				mem["camp_ang"] = wrapf(float(mem.get("camp_ang", 0.0)) + 0.045, -PI, PI)
				mem["intent"] = "guard_chair"
				return {"aim": float(mem["camp_ang"])}
			mem["intent"] = "guard_chair"
			var nav_g := _nav_step(state, reg, guard_pt.x, guard_pt.y, mem, 7, 9, Vector2i(-1, -1), 0.45)
			if bool(nav_g["interact"]):
				return {"interact": true}
			var dg_v: Vector2 = nav_g["dir"]
			return {"move_x": dg_v.x, "move_y": dg_v.y}

	# 6) 追蹤最後目擊記憶（不因過牆角一瞬間就丟人！延長至 8.5s 並銜接足跡追蹤）
	var last_p: Vector2 = mem.get("last_pos", Vector2(-1, -1))
	if last_p.x > 0.0 and now_t - float(mem.get("last_t", -99.0)) < 8.5:
		if _dist(rx, ry, last_p.x, last_p.y) > 1.3:
			mem["intent"] = "chase_last"
			var nav_l := _nav_step(state, reg, last_p.x, last_p.y, mem, 7, 9, Vector2i(-1, -1), 0.35)
			if bool(nav_l["interact"]):
				return {"interact": true}
			var dl_v: Vector2 = nav_l["dir"]
			return {"move_x": dl_v.x, "move_y": dl_v.y}
		else:
			mem["last_t"] = -99.0

	# 6.4) 搜索目標防徬徨鎖定（一旦鎖定足跡／報點／聽聲點，就連續走完至多 3.5s 或抵達 1.4 格內，絕不每幀在足跡↔聽聲↔巡邏之間前後來回踱步！）
	var sg: Vector2 = mem.get("search_goal", Vector2(-1.0, -1.0))
	var sg_until: float = float(mem.get("search_goal_until", -99.0))
	var sg_kind: String = str(mem.get("search_goal_kind", ""))
	if sg.x >= 0.0:
		var sg_done: bool = (_dist(rx, ry, sg.x, sg.y) <= 1.4) or (now_t >= sg_until) or (int(mem.get("stall_count", 0)) >= 2)
		if sg_done:
			mem["search_goal"] = Vector2(-1.0, -1.0)
			mem["search_goal_until"] = -99.0
			mem["search_goal_kind"] = ""
			mem["search_cd_until"] = now_t + 1.8 # 剛搜完一個點給 1.8s 冷卻，順勢推進巡邏而不原地折返
		else:
			mem["intent"] = sg_kind if sg_kind != "" else "search_locked"
			var nav_sg := _nav_step(state, reg, sg.x, sg.y, mem, 7, 9, Vector2i(-1, -1), 0.45)
			if bool(nav_sg["interact"]):
				return {"interact": true}
			var dsg: Vector2 = nav_sg["dir"]
			if dsg.length() > 0.05:
				return {"move_x": dsg.x, "move_y": dsg.y}
			mem["search_goal"] = Vector2(-1.0, -1.0)

	# 6.5) 足跡追蹤（心跳範圍內破陣者移動留痕；鎖定 3.0s 防折返）
	var can_search: bool = now_t >= float(mem.get("search_cd_until", -99.0))
	if can_search:
		var fp_tgt := _pick_track_print(state)
		if not fp_tgt.is_empty():
			var tx_fp: float = float(fp_tgt["x"])
			var ty_fp: float = float(fp_tgt["y"])
			var ex_fp: float = tx_fp + float(fp_tgt.get("dir_x", 0.0)) * 1.6
			var ey_fp: float = ty_fp + float(fp_tgt.get("dir_y", 0.0)) * 1.6
			if StationRules.can_stand_state(state, ex_fp, ey_fp, 0.30):
				tx_fp = ex_fp
				ty_fp = ey_fp
			if _dist(rx, ry, tx_fp, ty_fp) > 1.4:
				mem["search_goal"] = Vector2(tx_fp, ty_fp)
				mem["search_goal_until"] = now_t + 3.0
				mem["search_goal_kind"] = "track_footprints"
				mem["intent"] = "track_footprints"
				var nav_fp := _nav_step(state, reg, tx_fp, ty_fp, mem, 7, 9, Vector2i(-1, -1), 0.45)
				if bool(nav_fp["interact"]):
					return {"interact": true}
				var dfp_v: Vector2 = nav_fp["dir"]
				if dfp_v.length() > 0.05:
					return {"move_x": dfp_v.x, "move_y": dfp_v.y}

	# 6.7) 殘局 30s 未修機／治療的報點追蹤
	var rpings: Array = state.get("reveal_pings", [])
	if not rpings.is_empty():
		var rp_last: Dictionary = rpings[rpings.size() - 1]
		var rpv := Vector2(float(rp_last["x"]), float(rp_last["y"]))
		if _dist(rx, ry, rpv.x, rpv.y) > 1.4:
			mem["search_goal"] = rpv
			mem["search_goal_until"] = now_t + 4.0
			mem["search_goal_kind"] = "chase_reveal_ping"
			mem["intent"] = "chase_reveal_ping"
			var nav_rp := _nav_step(state, reg, rpv.x, rpv.y, mem, 7, 9, Vector2i(-1, -1), 0.45)
			if bool(nav_rp["interact"]):
				return {"interact": true}
			var drp: Vector2 = nav_rp["dir"]
			if drp.length() > 0.05:
				return {"move_x": drp.x, "move_y": drp.y}

	# 6.8) 裁決者聽聲辨位（鎖定 3.5s，隔高牆也能聽見修機 9.5／治療 7.5／開門 11／放板翻窗 14 格！）
	if can_search:
		var heard := _hear_sound_pos(state, reg)
		if heard.x >= 0.0 and _dist(rx, ry, heard.x, heard.y) > 1.4:
			mem["search_goal"] = heard
			mem["search_goal_until"] = now_t + 3.5
			mem["search_goal_kind"] = "listen_sound"
			mem["intent"] = "listen_sound"
			var nav_sn := _nav_step(state, reg, heard.x, heard.y, mem, 7, 9, Vector2i(-1, -1), 0.45)
			if bool(nav_sn["interact"]):
				return {"interact": true}
			var dsn: Vector2 = nav_sn["dir"]
			if dsn.length() > 0.05:
				return {"move_x": dsn.x, "move_y": dsn.y}

	# 7) 巡邏控場（殘局僅剩 1 人且記住裂隙位置時，直撲裂隙截人！開局前 22s 依公開 12 格選點直撲軟位！）
	var goal := Vector2(28.5, 22.5)
	var hatch_r: Dictionary = state.get("hatch", {})
	var alive_r := 0
	for sr_c in StationRules.survivor_list(state):
		if str(sr_c["state"]) not in ["escaped", "eliminated"]:
			alive_r += 1
	if alive_r == 1 and str(hatch_r.get("state", "hidden")) in ["closed", "open"]:
		goal = Vector2(float(hatch_r["x"]), float(hatch_r["y"]))
		if _dist(rx, ry, goal.x, goal.y) <= 2.2:
			mem["camp_ang"] = wrapf(float(mem.get("camp_ang", 0.0)) + 0.05, -PI, PI)
			mem["intent"] = "guard_hatch"
			return {"aim": float(mem["camp_ang"])}
	elif bool(state["gates_powered"]):
		var gates: Array = state["gates"]
		var gi: int = int(mem["patrol_idx"]) % gates.size()
		var g: Dictionary = gates[gi]
		goal = Vector2(float(g["x"]), float(g["y"]))
		if _dist(rx, ry, goal.x, goal.y) < 3.5:
			mem["patrol_idx"] = gi + 1
	elif now_t < 24.0 and not state.get("grid_deploy", {}).is_empty():
		var gd_p: Dictionary = state["grid_deploy"]
		var sc_list: Array = gd_p.get("surv_cells", [])
		var s_list_o: Array = StationRules.survivor_list(state)
		var best_o_idx := -1
		var best_o_sc := -999.0
		for oi in range(mini(sc_list.size(), s_list_o.size())):
			var oc_id: int = int(sc_list[oi])
			var o_rc: Rect2i = StationRoles.cell_bounds(oc_id)
			var oc_pt := Vector2(float(o_rc.position.x) + float(o_rc.size.x) * 0.5, float(o_rc.position.y) + float(o_rc.size.y) * 0.5)
			var o_cid: String = str(s_list_o[oi].get("char_id", "base_runner"))
			var role_pri: float = 20.0 if o_cid in ["sage", "ascetic", "base_runner"] else (12.0 if o_cid == "knight" else (4.0 if o_cid == "rockwall_guardian" else 0.0))
			var sc_o := role_pri - _dist(rx, ry, oc_pt.x, oc_pt.y) * 0.35
			if sc_o > best_o_sc:
				best_o_sc = sc_o
				best_o_idx = oi
		if best_o_idx >= 0:
			var tgt_rc: Rect2i = StationRoles.cell_bounds(int(sc_list[best_o_idx]))
			goal = Vector2(float(tgt_rc.position.x) + float(tgt_rc.size.x) * 0.5, float(tgt_rc.position.y) + float(tgt_rc.size.y) * 0.5)
			if not bool(mem.get("logged_open_pick", false)):
				mem["logged_open_pick"] = true
				var o_nm: String = str(s_list_o[best_o_idx]["name"])
				StationRules.add_event(state, "director_note", "【開局選點】%s 直撲目標區域鎖定 %s！" % [str(reg["name"]), o_nm], {"x": goal.x, "y": goal.y})
	else:
		var robs := StationRules.observe_for_regulator(state)
		var m_list: Array = robs.get("machines", [])
		var unfinished: Array = []
		for um in m_list:
			if not bool(um["done"]):
				unfinished.append(um)
		if unfinished.size() > 0:
			# 巡邏目標鎖定 6.0s（到達 3.8 格內或該機已解封才換下一台），徹底消滅兩台電機之間來回折返！
			var locked_mid: String = str(mem.get("patrol_lock_id", ""))
			var locked_m = null
			if locked_mid != "" and now_t < float(mem.get("patrol_lock_until", -99.0)):
				for um_l in unfinished:
					if str(um_l["id"]) == locked_mid:
						locked_m = um_l
						break
			var m2: Dictionary = unfinished[int(mem["patrol_idx"]) % unfinished.size()]
			if locked_m != null:
				m2 = locked_m
			else:
				var best_m = null
				var best_pri := -999.0
				for um2 in unfinished:
					if bool(um2.get("active", false)):
						var d_um := _dist(rx, ry, float(um2["x"]), float(um2["y"]))
						var pri: float = float(um2.get("shake_level", 1)) * 12.0 - d_um * 0.45
						if pri > best_pri:
							best_pri = pri
							best_m = um2
				if best_m != null:
					m2 = best_m
				mem["patrol_lock_id"] = str(m2["id"])
				mem["patrol_lock_until"] = now_t + 6.0
			goal = Vector2(float(m2["x"]), float(m2["y"]))
			if _dist(rx, ry, goal.x, goal.y) < 3.8 or int(mem.get("stall_count", 0)) >= 2:
				mem["patrol_idx"] = int(mem["patrol_idx"]) + 1
				mem["patrol_lock_id"] = ""
				mem["patrol_lock_until"] = -99.0
				mem["stall_count"] = 0

	mem["intent"] = "patrol"
	var nav_p := _nav_step(state, reg, goal.x, goal.y, mem, 7, 9, Vector2i(-1, -1), 0.50)
	if bool(nav_p["interact"]):
		return {"interact": true}
	var dp_v: Vector2 = nav_p["dir"]
	if dp_v.length() < 0.05:
		dp_v = _open_escape_dir(state, rx, ry, goal - Vector2(rx, ry), 0.25)
	return {"move_x": dp_v.x, "move_y": dp_v.y}

static func _hear_sound_pos(state: Dictionary, reg: Dictionary) -> Vector2:
	# 真實聽覺系統：隔著高牆 '#' 也能聽見耳距內的修機聲／治療聲／開門聲／放板翻窗巨響
	var rx := float(reg["x"])
	var ry := float(reg["y"])
	var now_t := float(state["time"])
	var best_pt := Vector2(-1.0, -1.0)
	var best_sc := -999.0
	# 1) 近期交互巨響事件（僅近距離能聽清：放板／砸板／翻窗／翻板 5.5 格，2.5s 內有效）
	var evs: Array = state.get("events", [])
	for i in range(evs.size() - 1, maxi(-1, evs.size() - 16), -1):
		var ev: Dictionary = evs[i]
		var age: float = now_t - float(ev.get("t", -99.0))
		if age > 2.5:
			break
		var ek: String = str(ev.get("kind", ""))
		if ek in ["pallet_drop", "pallet_stun", "vault_window", "vault_pallet"]:
			var ep := Vector2(float(ev.get("x", -1.0)), float(ev.get("y", -1.0)))
			if ep.x < 0.0:
				continue
			var d_ev := _dist(rx, ry, ep.x, ep.y)
			if d_ev <= 5.5:
				var sc_ev := 18.0 - d_ev * 2.0 - age * 2.5
				if sc_ev > best_sc:
					best_sc = sc_ev
					best_pt = ep
	# 2) 進行中的動作聲響（近距離隔牆可聽：開門 5.0 格／修機 4.5 格／治療 3.5 格）
	for s in StationRules.survivor_list(state):
		if str(s["state"]) not in ["healthy", "injured"]:
			continue
		var act = s.get("action", null)
		if act == null or not (act is Dictionary):
			continue
		var at: String = str(act.get("type", ""))
		var hear_r := 0.0
		var pri := 0.0
		if at == "open_gate":
			hear_r = 5.0; pri = 16.0
		elif at == "decode":
			hear_r = 4.5; pri = 14.0
		elif at == "heal":
			hear_r = 3.5; pri = 12.0
		else:
			continue
		var ds := _dist(rx, ry, float(s["x"]), float(s["y"]))
		if ds <= hear_r:
			var sc_s := pri - ds * 0.8
			if sc_s > best_sc:
				best_sc = sc_s
				best_pt = Vector2(float(s["x"]), float(s["y"]))
	return best_pt

static func _pick_track_print(state: Dictionary) -> Dictionary:
	# 只讀 StationRules.footprint_intel 的公開欄位（x/y/方向/新鮮度/mixed），新鮮度優先、混雜略加分
	var fps: Array = StationRules.footprint_intel(state)
	var best: Dictionary = {}
	var best_sc := -999.0
	for fp in fps:
		var age: float = float(fp.get("age", 99.0))
		if age > 4.2:
			continue
		var sc: float = float(fp.get("fresh", 0.0)) + (0.12 if bool(fp.get("mixed", false)) else 0.0)
		if sc > best_sc:
			best_sc = sc
			best = fp
	return best

static func _pick_pro_hunter_target(state: Dictionary, reg: Dictionary, occ_ch: Variant, max_d: float, mem: Dictionary = {}) -> Variant:
	var rx := float(reg["x"])
	var ry := float(reg["y"])
	var now_t := float(state["time"])
	var prev_id: String = str(mem.get("chase_id", ""))
	var chase_start: float = float(mem.get("chase_start_t", now_t))
	var best = null
	var best_sc := 9999.0
	for s in StationRules.survivor_list(state):
		if s["state"] != "healthy" and s["state"] != "injured":
			continue
		if bool(s.get("on_bastion", false)):
			continue
		var d := _dist(rx, ry, float(s["x"]), float(s["y"]))
		var tier := StationRules.classify_regulator_sight(state, reg, s)
		if tier == "hidden":
			continue
		if tier == "silhouette" and d > minf(max_d, 18.0):
			continue
		if tier == "clear" and d > max_d:
			continue
		# 戰術換抓權重（對標真人監管邏輯：鎖追受傷目標，絕不因牆角晃一眼就丟殘血轉抓健康風羽！）
		var sc := d
		var s_cid: String = str(s.get("char_id", "base_runner"))
		var is_wounded: bool = (str(s["state"]) == "injured") or (float(s.get("hp", 2.0)) < 1.99)
		if float(s.get("oath_guard_t", 0.0)) > 1.5:
			sc += 18.0
		if is_wounded:
			sc -= 8.0
		if str(s["id"]) == prev_id:
			if is_wounded:
				sc -= 22.0 # 死咬已經砍到（含三頭犬 0.5 傷）的目標，絕不中途放跑！
			elif now_t - chase_start < 22.0:
				sc -= 16.0 # 專心追擊開局鎖定目標 22s，絕不因別人路過晃一眼就亂換抓！
		if int(s.get("chair_count", 0)) >= 1:
			sc -= 5.0
		if s_cid in ["sage", "ascetic", "base_runner"]:
			sc -= 4.0
		if now_t < 45.0 and not is_wounded and s_cid in ["revenant", "rockwall_guardian", "knight"]:
			sc += 22.0 if d > 2.4 else 8.0 # 開局前 45 秒嚴格避開救人位／扛刀位，優先抓軟位／修機位！
		if s["action"] != null and str(s["action"].get("type", "")) == "decode":
			sc -= 2.5
		if str(s["id"]) == prev_id and now_t - chase_start > 22.0 and not is_wounded and s_cid in ["gale_feather", "rockwall_guardian"]:
			sc += 12.0
		if float(s.get("invuln", 0.0)) > 0.2:
			sc += 4.0
		if occ_ch != null and _dist(float(s["x"]), float(s["y"]), float(occ_ch["x"]), float(occ_ch["y"])) <= 10.0:
			sc -= 6.0
		if sc < best_sc:
			best_sc = sc
			best = s
	if best != null:
		var bid: String = str(best["id"])
		if bid != prev_id:
			if prev_id != "" and now_t - float(mem.get("last_switch_note_t", -99.0)) > 14.0 and now_t - chase_start > 10.0:
				var why := "轉壓更關鍵目標" if float(best.get("oath_guard_t", 0.0)) <= 0.1 else "避開誓約"
				var prev_p := StationRules.get_player(state, prev_id)
				if not prev_p.is_empty() and str(prev_p["state"]) in ["healthy", "injured"]:
					mem["last_switch_note_t"] = now_t
					StationRules.add_event(state, "director_note", "【換抓】%s 放棄 %s → 轉頭壓制 %s（%s）！" % [str(reg["name"]), str(prev_p["name"]), str(best["name"]), why], {"x": best["x"], "y": best["y"]})
			mem["chase_id"] = bid
			mem["chase_start_t"] = now_t
	return best

# =====================================================================
# 職業級破陣者 Bot（會翻窗／翻板繞大房、精準板暈、無畏頂守屍強救、零邊界抖動）
# =====================================================================
static func _open_escape_dir(state: Dictionary, px: float, py: float, base: Vector2, r_chk: float = 0.25) -> Vector2:
	# 躲避預警區時的無腦直線逃逸常撞牆／卡角落（例如貼牆時逕直往牆外跑、或往地圖邊界跑），
	# 改為沿基準方向扇形掃描可站點，挑「走得最遠又最接近原方向」的暢通方向；原方向全程暢通就直接用原方向（零額外成本）。
	var b := base.normalized() if base.length() > 0.05 else Vector2(0.0, 1.0)
	var best := b
	var best_sc := -999.0
	for deg in [0.0, 32.0, -32.0, 64.0, -64.0, 100.0, -100.0, 140.0, -140.0]:
		var d := b.rotated(deg_to_rad(deg))
		var clr := 0.0
		for sd in [0.30, 0.60, 0.95, 1.35]:
			if StationRules.can_stand_state(state, px + d.x * sd, py + d.y * sd, r_chk):
				clr += 1.0
			else:
				break
		if deg == 0.0 and clr >= 4.0:
			return d
		var sc := clr * 3.0 - absf(deg) * 0.02
		if sc > best_sc:
			best_sc = sc
			best = d
	return best

static func step_survivor(state: Dictionary, p: Dictionary, mem: Dictionary) -> Dictionary:
	var st_name: String = str(p["state"])
	var cid: String = str(p.get("char_id", "base_runner"))
	var reg := StationRules.regulator_of(state)
	var px := float(p["x"])
	var py := float(p["y"])
	var rx := float(reg["x"])
	var ry := float(reg["y"])
	var d_reg := _dist(px, py, rx, ry)

	# 活屍倒地時：裁決者逼近 4.8 格準備攝縛 → 立即埋地賴場 20s！苦行僧倒地且身邊有隊友 → 傳遞苦行條！
	if st_name == "downed":
		if cid == "revenant" and not bool(p.get("burrowed", false)) and int(p.get("burrow_charges", 0)) > 0 and float(p.get("burrow_cd", 0.0)) <= 0.0 and d_reg <= 4.8:
			mem["intent"] = "burrow"
			return {"skill1": true}
		if cid == "ascetic" and float(p.get("ascetic_bars", 0.0)) >= 1.0 and float(p.get("ascetic_transfer_cd", 0.0)) <= 0.0:
			for al_d in StationRules.survivor_list(state):
				if str(al_d["id"]) != str(p["id"]) and al_d["state"] in ["healthy", "injured"] and int(al_d.get("ascetic_gifted_bars", 0)) < 2 and _dist(px, py, float(al_d["x"]), float(al_d["y"])) <= 2.9:
					mem["intent"] = "ascetic_transfer_downed"
					return {"skill2": true}
		return {}

	if st_name != "healthy" and st_name != "injured":
		return {}
	if p["action"] != null and (str(p["action"]["type"]) in ["vault_window", "vault_pallet", "plant_staff", "infuse_machine"]):
		return {}
	if bool(p.get("on_bastion", false)):
		# 若裁決者已走遠（> 4.5 格）或有隊友在尖刺上需要救援，立刻主動下土堡支援，絕不在高台上發呆 10 秒看隊友過半！
		var need_dismount: bool = (d_reg > 4.5)
		if not need_dismount:
			var ch_b = _nearest_chair(state, px, py, true)
			if ch_b != null and _should_rescue(state, p, ch_b):
				need_dismount = true
		if need_dismount:
			mem["intent"] = "bastion_dismount"
			return {"skill2": true}
		return {}

	# 0.05) 近距離聽聲／偵測迎面而來的【波動】彈道（優先於賢者技能等一切動作）：騎士立即舉盾減傷、有殘影可閃避、其餘側向橫閃！
	if not bool(mem.get("passive", false)) and (st_name == "healthy" or st_name == "injured"):
		for pj in state.get("projectiles", []):
			var pjx := float(pj.get("x", -99.0))
			var pjy := float(pj.get("y", -99.0))
			var d_pj := _dist(px, py, pjx, pjy)
			if d_pj > 5.5:
				continue
			var pdir := Vector2(float(pj.get("dx", 1.0)), float(pj.get("dy", 0.0)))
			if pdir.length() < 0.01:
				continue
			pdir = pdir.normalized()
			var rel_p := Vector2(px - pjx, py - pjy)
			var fwd := rel_p.dot(pdir)
			var lat := absf(rel_p.x * pdir.y - rel_p.y * pdir.x)
			var hit_r := float(pj.get("hit_r", 0.45))
			if fwd >= -0.2 and fwd <= 5.5 and lat <= hit_r + 0.95:
				if cid == "knight" and float(p.get("stamina", 0.0)) >= 1.0 and float(p.get("shield_cd", 0.0)) <= 0.0 and float(p.get("shield_t", 0.0)) <= 0.0:
					mem["intent"] = "knight_shield_wave"
					return {"skill1": true}
				var perp := Vector2(-pdir.y, pdir.x)
				if rel_p.dot(perp) < 0.0:
					perp = -perp
				var esc_w := _open_escape_dir(state, px, py, perp)
				if StationTalents.has_major(p, "phase_step") and d_pj <= 3.8 and float(p.get("phase_cd", 0.0)) <= 0.0 and float(p.get("invuln", 0.0)) <= 0.0:
					mem["intent"] = "dodge_wave_phase"
					return {"move_x": esc_w.x, "move_y": esc_w.y, "talent": true}
				mem["intent"] = "dodge_wave"
				return {"move_x": esc_w.x, "move_y": esc_w.y}

	# 0.1) 賢者【傳導減 CD】：全圖掃描需要冷卻調度的隊友（上尖刺／被追擊／主動技能冷卻中），
	#      同一隊友 30s 內最多 2 次（第 3 次免疫）；只花在真正能縮減 ≥0.5s 的目標上。
	if cid == "sage" and int(p.get("sage_charges", 0)) >= 1 and float(p.get("sage_cast_cd", 0.0)) <= 0.0:
		var best_ally := ""
		var best_score := 0.5
		for ally in StationRules.survivor_list(state):
			if str(ally["id"]) == str(p["id"]):
				continue
			if str(ally["state"]) in ["escaped", "eliminated"]:
				continue
			if StationRoles.sage_link_window_count(p, str(ally["id"]), float(state["time"])) >= 2:
				continue
			var factor: float = StationRoles.sage_link_factor(StationRoles.sage_link_window_count(p, str(ally["id"]), float(state["time"])))
			var plan: Dictionary = StationRoles._sage_link_plan(ally, factor)
			var est: float = float(plan.get("total", 0.0))
			if est <= best_score:
				continue
			var sc_a := est
			var ally_chair = _nearest_chair(state, float(ally["x"]), float(ally["y"]), false)
			if ally_chair != null:
				sc_a += 4.0
			if _dist(rx, ry, float(ally["x"]), float(ally["y"])) <= 6.0:
				sc_a += 2.0
			if sc_a > best_score:
				best_score = sc_a
				best_ally = str(ally["id"])
		if best_ally != "":
			mem["intent"] = "sage_link"
			return {"skill2": true, "skill2_target_id": best_ally}

	var passive: bool = bool(mem.get("passive", false))
	var is_pro_s: bool = (str(mem.get("ai_tier", "standard")) == "pro")

	# 0) 角色專屬防禦／干擾技能（pro 檔支援遠距離主動干擾／ob！）
	if cid == "rockwall_guardian":
		if d_reg <= 2.6 and float(p.get("stomp_charges", 0.0)) >= 1.0 and float(p.get("stomp_min_cd", 0.0)) <= 0.0:
			var aim_r := atan2(ry - py, rx - px)
			mem["intent"] = "stomp"
			return {"skill1": true, "aim": aim_r}
		if st_name == "injured" and d_reg <= 3.6 and float(p.get("bastion_cd", 0.0)) <= 0.0:
			mem["intent"] = "bastion"
			return {"skill2": true}
	elif cid == "knight":
		if is_pro_s and reg["carrying_id"] != null and d_reg <= 11.0 and d_reg > 2.45 and float(p.get("stamina", 0.0)) >= 1.0:
			mem["intent"] = "knight_ob_chase"
			var nav_ob := _nav_step(state, p, rx, ry, mem, 3, 4, Vector2i(-1, -1), 0.30)
			var dob: Vector2 = nav_ob["dir"]
			return {"move_x": dob.x, "move_y": dob.y, "interact": bool(nav_ob["interact"])}
		if reg["carrying_id"] != null and d_reg <= 3.15 and float(p.get("stamina", 0.0)) >= 1.0 and float(p.get("slash_cd", 0.0)) <= 0.0:
			mem["intent"] = "knight_save_slash"
			return {"skill2": true}
		if d_reg <= 2.7 and float(reg.get("recovery", 0.0)) <= 0.0 and float(p.get("stamina", 0.0)) >= 1.0:
			var hf_k := Vector2(cos(float(reg.get("facing", 0.0))), sin(float(reg.get("facing", 0.0))))
			var to_k := Vector2(px - rx, py - ry)
			var back_ok_k: bool = (to_k.length() < 0.01) or (hf_k.dot(to_k.normalized()) <= 0.25)
			if float(p.get("shield_cd", 0.0)) <= 0.0 and float(p.get("shield_t", 0.0)) <= 0.0 and st_name == "healthy" and d_reg <= 2.15:
				mem["intent"] = "knight_shield"
				return {"skill1": true}
			elif float(p.get("slash_cd", 0.0)) <= 0.0 and back_ok_k and d_reg <= 3.10:
				mem["intent"] = "knight_slash"
				return {"skill2": true}
	elif cid == "sage":
		if d_reg <= 6.5 and int(p.get("sage_charges", 0)) >= 1 and float(p.get("sage_cast_cd", 0.0)) <= 0.0 and p["action"] == null:
			mem["intent"] = "sage_slow_card"
			return {"skill3": true}
	elif cid == "ascetic":
		if float(p.get("ascetic_bars", 0.0)) >= 1.0 and float(p.get("ascetic_transfer_cd", 0.0)) <= 0.0:
			for al_t in StationRules.survivor_list(state):
				if str(al_t["id"]) != str(p["id"]) and al_t["state"] in ["healthy", "injured"] and float(al_t.get("ascetic_gifted_pct", 0.0)) < 0.50 and _dist(px, py, float(al_t["x"]), float(al_t["y"])) <= 4.1:
					if al_t["action"] != null and str(al_t["action"].get("type", "")) == "decode":
						mem["intent"] = "ascetic_transfer"
						return {"skill2": true}

	# 0.1) 躲避公開可見的紅圈／預警區（烈波 zone_wave、爆波 burst_wave、虛空傳送落點 teleport — 所有玩家肉眼都看得到！）
	for bw in state.get("burst_waves", []):
		var dbw := _dist(px, py, float(bw["x"]), float(bw["y"]))
		if dbw <= float(bw.get("outer_r", 5.0)) + 0.6:
			var esc_b := Vector2(px - float(bw["x"]), py - float(bw["y"]))
			esc_b = _open_escape_dir(state, px, py, esc_b)
			if StationTalents.has_major(p, "phase_step") and dbw <= 3.0 and float(p.get("phase_cd", 0.0)) <= 0.0:
				mem["intent"] = "dodge_burst_flywheel"
				return {"move_x": esc_b.x, "move_y": esc_b.y, "talent": true}
			mem["intent"] = "dodge_burst"
			return {"move_x": esc_b.x, "move_y": esc_b.y}
	var rescue_ch_pre = _nearest_chair(state, px, py, true)
	var committing_rescue: bool = (not passive and rescue_ch_pre != null and not _chair_has_staff(state, str(rescue_ch_pre["id"])) and _should_rescue(state, p, rescue_ch_pre))
	for zw in state.get("zone_waves", []):
		# 若正在衝刺救人且椅子就在烈波旁 6.5 格內，絕不在烈波邊緣反覆進退抽搐！
		if committing_rescue and _dist(float(rescue_ch_pre["x"]), float(rescue_ch_pre["y"]), float(zw["x"]), float(zw["y"])) <= 6.5:
			continue
		var dzw := _dist(px, py, float(zw["x"]), float(zw["y"]))
		if dzw <= float(zw.get("radius", 2.9)) + 0.45:
			var esc_z := Vector2(px - float(zw["x"]), py - float(zw["y"]))
			esc_z = _open_escape_dir(state, px, py, esc_z)
			mem["target_m"] = "" # 主動換機，別死蹲在烈波裡挨彈！
			mem["intent"] = "dodge_zone_wave"
			return {"move_x": esc_z.x, "move_y": esc_z.y}
	for tpe in state.get("teleports", []):
		var dtp := _dist(px, py, float(tpe["dx"]), float(tpe["dy"]))
		if dtp <= 6.5:
			var esc_t := Vector2(px - float(tpe["dx"]), py - float(tpe["dy"]))
			esc_t = _open_escape_dir(state, px, py, esc_t)
			mem["target_m"] = ""
			mem["intent"] = "dodge_teleport"
			return {"move_x": esc_t.x, "move_y": esc_t.y}

	# 0.25) 頂著守屍硬救優先！（由 team_board 統一指派唯一救人位並執行【卡血救人】節奏！）
	var tb: Dictionary = mem.get("team_board", {})
	var chased_id_tb: String = str(tb.get("chased_id", ""))
	var ob_kid_tb: String = str(tb.get("ob_knight_id", ""))
	var ob_tid_tb: String = str(tb.get("ob_target_id", ""))
	var tb_rescuer: String = str(tb.get("rescuer_id", ""))
	var tb_rescue_go: bool = bool(tb.get("rescue_go", true))
	var occ_ch_first = _nearest_chair(state, px, py, true)
	var is_my_rescue: bool = (occ_ch_first != null and not _chair_has_staff(state, str(occ_ch_first["id"]))) and (
		(tb_rescuer == str(p["id"]) and tb_rescue_go)
		or (tb_rescuer == "" and _should_rescue(state, p, occ_ch_first))
	)
	if not passive and occ_ch_first != null and not _chair_has_staff(state, str(occ_ch_first["id"])) and (is_my_rescue or (p["action"] != null and str(p["action"].get("type", "")) == "rescue")):
		var dc_f := _dist(px, py, float(occ_ch_first["x"]), float(occ_ch_first["y"]))
		var occ_p := StationRules.get_player(state, str(occ_ch_first["occupant"]))
		var occ_ct: float = float(occ_p.get("chair_time", 0.0)) if not occ_p.is_empty() else 0.0
		# 已在讀條救援中：直接一口氣讀完 0.72s，禁止中途切去舉盾／踐踏或因邊界抖動取消（根治 RESCUE_CANCEL_LOOP！）
		if p["action"] != null and str(p["action"].get("type", "")) == "rescue":
			mem["rescue_commit"] = true
			mem["bait_start_t"] = -99.0
			mem["intent"] = "rescue_commit"
			return {"interact": true}
		var urgent_chair: bool = (occ_ct >= 18.0 and occ_ct < 30.0) or (occ_ct >= 44.0)
		var any_healthy_free := false
		for ally_h in StationRules.survivor_list(state):
			if str(ally_h["state"]) == "healthy":
				any_healthy_free = true
				break
		var brave_commit: bool = (st_name == "healthy") \
			or (cid == "revenant") \
			or (not any_healthy_free) \
			or urgent_chair \
			or (float(reg.get("recovery", 0.0)) > 0.4) \
			or (float(reg.get("stun_t", 0.0)) > 0.4) \
			or (float(p.get("invuln", 0.0)) > 0.15)
		if brave_commit:
			if cid == "revenant" and int(p.get("staff_charges", 0)) > 0 and float(p.get("staff_cd", 0.0)) <= 0.0 and dc_f <= 3.7:
				if d_reg > 2.25 or float(reg.get("recovery", 0.0)) > 0.50 or float(reg.get("stun_t", 0.0)) > 0.50 or float(p.get("invuln", 0.0)) > 0.15:
					mem["intent"] = "plant_staff"
					mem["rescue_commit"] = false
					return {"skill2": true}
			if cid == "rockwall_guardian" and d_reg <= 3.6 and float(p.get("stomp_charges", 0.0)) >= 1.0 and float(p.get("stomp_min_cd", 0.0)) <= 0.0:
				mem["intent"] = "rescue_stomp"
				return {"skill1": true}
			if cid == "knight" and d_reg <= 2.6 and float(reg.get("recovery", 0.0)) <= 0.0 and float(p.get("stamina", 0.0)) >= 1.0 and float(p.get("shield_cd", 0.0)) <= 0.0 and float(p.get("shield_t", 0.0)) <= 0.0:
				mem["intent"] = "rescue_shield"
				return {"skill1": true}
			if dc_f <= 1.05 and StationRules.has_interact_los(state, px, py, float(occ_ch_first["x"]), float(occ_ch_first["y"])):
				var safe_grab: bool = bool(mem.get("rescue_commit", false)) \
					or (p["action"] != null and str(p["action"].get("type", "")) == "rescue") \
					or (d_reg > 2.35) \
					or (float(reg.get("recovery", 0.0)) > 0.40) \
					or (float(reg.get("stun_t", 0.0)) > 0.40) \
					or (float(p.get("invuln", 0.0)) > 0.15) \
					or (st_name == "injured") \
					or urgent_chair
				if safe_grab:
					mem["rescue_commit"] = true
					mem["bait_start_t"] = -99.0
					mem["intent"] = "rescue_commit"
					return {"interact": true}
				var now_rb := float(state["time"])
				if float(mem.get("bait_start_t", -99.0)) < 0.0:
					mem["bait_start_t"] = now_rb
				if now_rb - float(mem["bait_start_t"]) >= 0.45:
					mem["rescue_commit"] = true
					mem["bait_start_t"] = -99.0
					mem["intent"] = "rescue_commit"
					return {"interact": true}
				mem["intent"] = "rescue_bait"
				# 騙刀時微幅橫向抖步而非站樁吃震懾
				var j_ang: float = atan2(py - ry, px - rx) + (1.35 if int(floor(now_rb * 4.0)) % 2 == 0 else -1.35)
				return {"move_x": cos(j_ang) * 0.55, "move_y": sin(j_ang) * 0.55}
			mem["rescue_commit"] = false
			mem["bait_start_t"] = -99.0
			mem["intent"] = "rescue_approach"
			var avoid_reg := Vector2i(int(floor(rx)), int(floor(ry))) if d_reg < 2.2 else Vector2i(-1, -1)
			var nav_r := _nav_step(state, p, float(occ_ch_first["x"]), float(occ_ch_first["y"]), mem, 3, 4, avoid_reg, 0.35)
			var dr_v: Vector2 = nav_r["dir"]
			return {"move_x": dr_v.x, "move_y": dr_v.y, "interact": bool(nav_r["interact"])}
	else:
		mem["rescue_commit"] = false
		mem["bait_t"] = 0.0

	# 0.28) 騎士保鏢掩護（OB 支援：修機位被追時主動貼身截擊／舉盾幫扛，讓修機位安全拉開！）
	if not passive and cid == "knight" and ob_kid_tb == str(p["id"]) and ob_tid_tb != "" and float(p.get("stamina", 0.0)) >= 1.0:
		var ob_t := StationRules.get_player(state, ob_tid_tb)
		if not ob_t.is_empty() and str(ob_t["state"]) in ["healthy", "injured"]:
			var d_ob_r := _dist(px, py, rx, ry)
			if d_ob_r <= 3.1 and float(p.get("slash_cd", 0.0)) <= 0.0 and float(reg.get("stun_t", 0.0)) <= 0.0:
				mem["intent"] = "ob_knight_slash"
				return {"aim": atan2(ry - py, rx - px), "skill2": true}
			if d_ob_r <= 2.3 and float(p.get("shield_cd", 0.0)) <= 0.0 and float(p.get("shield_t", 0.0)) <= 0.0 and st_name == "healthy":
				mem["intent"] = "ob_knight_shield"
				return {"skill1": true}
			# 切入裁決者與修機位之間
			var mid_x := lerpf(rx, float(ob_t["x"]), 0.45)
			var mid_y := lerpf(ry, float(ob_t["y"]), 0.45)
			mem["intent"] = "ob_knight_peel"
			var nav_ob := _nav_step(state, p, mid_x, mid_y, mem, 3, 4, Vector2i(-1, -1), 0.35)
			var dob: Vector2 = nav_ob["dir"]
			if dob.length() > 0.05:
				return {"move_x": dob.x, "move_y": dob.y, "interact": bool(nav_ob["interact"])}

	# 0.29) 防雙人溜鬼：若隊友正在被追擊且自己非救人／非 OB 位，靠近他 < 9.5 格時立刻拉開去修機！
	if not passive and chased_id_tb != "" and chased_id_tb != str(p["id"]) and ob_kid_tb != str(p["id"]) and tb_rescuer != str(p["id"]):
		var ch_p := StationRules.get_player(state, chased_id_tb)
		if not ch_p.is_empty() and str(ch_p["state"]) in ["healthy", "injured"]:
			var d_ch := _dist(px, py, float(ch_p["x"]), float(ch_p["y"]))
			if d_ch < 9.5 and d_reg > 5.0:
				var peel_dir := _open_escape_dir(state, px, py, Vector2(px - float(ch_p["x"]), py - float(ch_p["y"])))
				mem["intent"] = "peel_from_chase"
				return {"move_x": peel_dir.x, "move_y": peel_dir.y}

	# 0.5) 裂隙（地窖）已敞開 → 最後一名破陣者直接奔向裂隙逃脫！
	var h_b: Dictionary = state.get("hatch", {})
	if str(h_b.get("state", "hidden")) == "open":
		mem["intent"] = "hatch_rush"
		var nav_h := _nav_step(state, p, float(h_b["x"]), float(h_b["y"]), mem, 3, 4, Vector2i(-1, -1), 0.35)
		var dh_v: Vector2 = nav_h["dir"]
		return {"move_x": dh_v.x, "move_y": dh_v.y, "interact": bool(nav_h["interact"])}

	# 0.55) 已開啟的傳送陣就在 7 格內 → 直接衝陣撤離！
	if bool(state["gates_powered"]):
		for og in state["gates"]:
			if bool(og["open"]) and _dist(px, py, float(og["x"]), float(og["y"])) <= 7.0:
				mem["intent"] = "escape_rush"
				var nav_e := _nav_step(state, p, float(og["x"]), float(og["y"]), mem, 3, 4, Vector2i(-1, -1), 0.35)
				var de_v: Vector2 = nav_e["dir"]
				return {"move_x": de_v.x, "move_y": de_v.y, "interact": bool(nav_e["interact"])}

	# 1) 被追擊牽制（心跳越近警覺越高：任何心跳或紅光距離內絕不准再往監管臉上走！）
	var now_s := float(state["time"])
	var sight_tier := StationRules.classify_survivor_sight(state, p, reg)
	var flee_clear_r: float = 9.0 if bool(state["gates_powered"]) else 12.0
	# 騎士近距聽聲舉盾保護（不限滿血，殘血挨一刀會倒時更要主動舉盾擋下 0.5！）
	if cid == "knight" and d_reg <= 2.35 and float(p.get("stamina", 0.0)) >= 1.0 and float(p.get("shield_cd", 0.0)) <= 0.0 and float(p.get("shield_t", 0.0)) <= 0.0:
		if float(reg.get("recovery", 0.0)) <= 0.0 and float(reg.get("stun_t", 0.0)) <= 0.0:
			mem["intent"] = "knight_shield"
			return {"skill1": true}
	if (sight_tier == "clear" and d_reg < flee_clear_r) or (sight_tier == "heartbeat" and d_reg < 8.5) or (d_reg <= 5.0):
		mem["flee_until"] = now_s + 1.8
	if now_s < float(mem.get("flee_until", -99.0)) and d_reg < 14.0:
		var up_pal = StationRules.find_pallet_near(state, p, "upright")
		if up_pal != null and _dist(rx, ry, float(up_pal["x"]), float(up_pal["y"])) < 2.35:
			var pal_x := float(up_pal["x"])
			var pal_y := float(up_pal["y"])
			var d_pal_r := _dist(rx, ry, pal_x, pal_y)
			var v_p := Vector2(px - pal_x, py - pal_y)
			var v_r := Vector2(rx - pal_x, ry - pal_y)
			# 反向下板防護：若自己與裁決者在同一側且尚未進板中心砸暈範圍，絕不反向下板把自己關在同一側！
			var same_side: bool = (v_p.dot(v_r) > 0.08) and (d_pal_r > 0.85)
			if not same_side:
				mem["intent"] = "flee_pallet"
				return {"interact": true}
			else:
				# 先穿過板子到遠離裁決者的另一側，再反手下板
				var through := Vector2(pal_x - v_r.normalized().x * 0.85, pal_y - v_r.normalized().y * 0.85)
				var td := (through - Vector2(px, py)).normalized()
				mem["intent"] = "flee_cross_pallet"
				return {"move_x": td.x, "move_y": td.y}
		var fg: Vector2 = mem.get("flee_goal", Vector2(-1, -1))
		var fg_until: float = float(mem.get("flee_goal_until", -99.0))
		var need_new_fg: bool = (fg.x < 0.0) or (now_s >= fg_until) or (Vector2(px, py).distance_to(fg) < 2.5) or (Vector2(rx, ry).distance_to(fg) < Vector2(px, py).distance_to(fg) - 0.8)
		if need_new_fg:
			var has_wv := StationTalents.has_major(p, "wind_vault")
			var wv_win_rdy := has_wv and float(p.get("vault_win_cd", 0.0)) <= 0.0
			var wv_pal_rdy := has_wv and float(p.get("vault_pal_cd", 0.0)) <= 0.0
			fg = _pick_kite_anchor(state, px, py, rx, ry, wv_win_rdy, wv_pal_rdy)
			mem["flee_goal"] = fg
			mem["flee_goal_until"] = now_s + 2.0
		var avoid_f := Vector2i(int(floor(rx)), int(floor(ry))) if d_reg < 2.2 else Vector2i(-1, -1)
		var heads_f: Array = state.get("cerberus_heads", [])
		if not heads_f.is_empty():
			var h0: Dictionary = heads_f[0]
			if _dist(px, py, float(h0["x"]), float(h0["y"])) < 2.0:
				avoid_f = Vector2i(int(floor(float(h0["x"]))), int(floor(float(h0["y"]))))
		mem["intent"] = "flee"
		var nav_f := {"dir": Vector2.ZERO, "interact": false}
		var df_v := Vector2.ZERO
		if fg.x >= 0.0:
			nav_f = _nav_step(state, p, fg.x, fg.y, mem, 3, 4, avoid_f, 0.35)
			df_v = nav_f["dir"]
		if df_v.length() < 0.05:
			# 無有效拉點（錨點全在封死地下室等不可達區）或路徑為空：絕不原地回傳零向量乾等挨刀，
			# 立刻沿背離裁決者的最開闊方向逃逸，並清掉錨點待下拍重挑。
			var away_f := Vector2(px - rx, py - ry)
			away_f = away_f.normalized() if away_f.length() > 0.05 else Vector2(1, 0)
			df_v = _open_escape_dir(state, px, py, away_f, 0.25)
			mem["flee_goal"] = Vector2(-1, -1)
			mem["flee_goal_until"] = -99.0
			mem["path"] = []
			mem["goal"] = Vector2(-1, -1)
		# 飛輪效應：貼臉(<=2.8 格)躲刀／閃技能！
		if StationTalents.has_major(p, "phase_step") and d_reg <= 2.8 and float(p.get("phase_cd", 0.0)) <= 0.0 and float(p.get("invuln", 0.0)) <= 0.0 and df_v.length() > 0.05:
			mem["intent"] = "phase_step"
			return {"move_x": df_v.x, "move_y": df_v.y, "talent": true}
		# 風羽行者：智慧旋風突進（僅在真正受威脅 d_reg <= 4.4 時交，先掃描 5 角度避開牆面與隊友！）
		if cid == "gale_feather" and d_reg <= 4.4 and int(p.get("gale_charges", 0)) > 0 and float(p.get("gale_cd", 0.0)) <= 0.0 and float(p.get("gale_land_t", 0.0)) <= 0.0:
			var base_g := Vector2(px - rx, py - ry)
			base_g = base_g.normalized() if base_g.length() > 0.05 else df_v.normalized()
			var best_gd := Vector2.ZERO
			var best_gsc := -999.0
			for deg_g in [0.0, 28.0, -28.0, 56.0, -56.0]:
				var cg := base_g.rotated(deg_to_rad(deg_g))
				var clr := 0.0
				for sd_g in [1.2, 2.5, 3.8]:
					if StationRules.can_stand_state(state, px + cg.x * sd_g, py + cg.y * sd_g, 0.25):
						clr += 1.0
					else:
						break
				if clr < 2.0:
					continue # 絕不撞 0.5 格前的牆！
				var gsc := clr * 3.0 - absf(deg_g) * 0.03
				var end_g := Vector2(px + cg.x * 3.8, py + cg.y * 3.8)
				for tm_g in StationRules.survivor_list(state):
					if str(tm_g["id"]) != str(p["id"]) and tm_g["state"] in ["healthy", "injured"] and end_g.distance_to(Vector2(float(tm_g["x"]), float(tm_g["y"]))) < 6.0:
						gsc -= 4.0
				if gsc > best_gsc:
					best_gsc = gsc
					best_gd = cg
			if best_gd.length() > 0.1:
				mem["intent"] = "gale_dash"
				return {"move_x": best_gd.x, "move_y": best_gd.y, "skill1": true}
		return {"move_x": df_v.x, "move_y": df_v.y, "interact": bool(nav_f["interact"])}
	else:
		mem["flee_until"] = -99.0

	if passive:
		return {}

	# 2) 通電後前往傳送陣開陣撤離（pro 檔分兩邊點門，絕不擠在同一扇門浪費時間！）
	if bool(state["gates_powered"]):
		var g = _best_gate(state, px, py, rx, ry, is_pro_s, str(p["id"]))
		if g != null:
			var dg := _dist(px, py, float(g["x"]), float(g["y"]))
			if not bool(g["open"]) and dg <= 1.38 and StationRules.has_interact_los(state, px, py, float(g["x"]), float(g["y"])):
				mem["intent"] = "open_gate"
				return {"interact": true}
			mem["intent"] = "move_gate"
			var nav_gt := _nav_step(state, p, float(g["x"]), float(g["y"]), mem, 3, 4, Vector2i(-1, -1), 0.45)
			var dgt: Vector2 = nav_gt["dir"]
			return {"move_x": dgt.x, "move_y": dgt.y, "interact": bool(nav_gt["interact"])}

	# 3) 隊友倒地／受傷補狀態（收到「半血需要摸」報點時，主動走過去摸滿再補機，杜絕半血送雙倒！）
	var ht = StationRules.find_heal_target_near(state, p)
	if ht != null and d_reg > 9.0:
		mem["intent"] = "heal"
		return {"interact": true}
	var nh_ids: Array = tb.get("needs_heal_ids", [])
	if st_name == "healthy" and d_reg > 10.0 and not nh_ids.is_empty() and tb_rescuer != str(p["id"]) and ob_kid_tb != str(p["id"]):
		var best_nh = null
		var best_nh_d := 12.5
		for nid in nh_ids:
			var ns_id := str(nid)
			if ns_id == str(p["id"]):
				continue
			var np := StationRules.get_player(state, ns_id)
			if np.is_empty() or str(np["state"]) not in ["downed", "injured"]:
				continue
			var dnp := _dist(px, py, float(np["x"]), float(np["y"]))
			if dnp < best_nh_d:
				best_nh_d = dnp
				best_nh = np
		if best_nh != null:
			mem["intent"] = "move_heal"
			var nav_hl := _nav_step(state, p, float(best_nh["x"]), float(best_nh["y"]), mem, 3, 4, Vector2i(-1, -1), 0.45)
			var dhl: Vector2 = nav_hl["dir"]
			if dhl.length() > 0.05:
				return {"move_x": dhl.x, "move_y": dhl.y, "interact": bool(nav_hl["interact"])}

	# 4) 分路修機（含殘局最後一台【壓機等大心臟】配合！）
	var m = _pick_machine(state, p, mem)
	if m != null:
		var dm := _dist(px, py, float(m["x"]), float(m["y"]))
		if dm <= 1.38 and StationRules.has_interact_los(state, px, py, float(m["x"]), float(m["y"])):
			# 壓機戰術（pro 檔指揮配合）：剩最後 1 台且進度 >= 96% 時，若隊友正在被追擊且尚健康，先停手壓住等隊友吃刀再開大心臟！
			var need_t_p: float = float(state["config"]["machine_decode_time"])
			if is_pro_s and int(state["machines_done"]) == int(state["config"]["machines_needed"]) - 1 and float(m["progress"]) >= need_t_p * 0.96:
				var ally_healthy_chased := false
				for al_p in StationRules.survivor_list(state):
					if str(al_p["id"]) == str(p["id"]):
						continue
					if str(al_p["state"]) == "healthy" and _dist(float(al_p["x"]), float(al_p["y"]), rx, ry) <= 10.0:
						ally_healthy_chased = true
						break
				if ally_healthy_chased:
					var now_ph := float(state["time"])
					if float(mem.get("prime_start_t", -99.0)) < 0.0:
						mem["prime_start_t"] = now_ph
					if now_ph - float(mem["prime_start_t"]) < 12.0:
						if not bool(mem.get("logged_prime", false)):
							mem["logged_prime"] = true
							StationRules.add_event(state, "director_note", "【壓機配合】%s 將最後一台壓至 97%%，等待隊友吃刀開餘燼復燃！" % str(p["name"]), {"x": m["x"], "y": m["y"]})
						mem["intent"] = "prime_hold"
						return {}
			mem["intent"] = "decode"
			# 賢者：開始解印時若律動就緒 → 邊修邊開【自修律動】（15s 內解印 130%）
			if cid == "sage" and float(p.get("sage_self_t", 0.0)) <= 0.0 and int(p.get("sage_charges", 0)) >= 1 and float(p.get("sage_cast_cd", 0.0)) <= 0.0:
				mem["intent"] = "decode_sage_rhythm"
				return {"interact": true, "skill1": true}
			# 苦行僧：有滿條且在修機 → 直接灌注 +20%！
			if cid == "ascetic" and float(p.get("ascetic_bars", 0.0)) >= 1.0 and float(p.get("ascetic_infuse_cd", 0.0)) <= 0.0:
				mem["intent"] = "ascetic_infuse"
				return {"skill1": true}
			# 受贈隊友：持有受贈苦行條 → 灌注 +12%！
			if int(p.get("ascetic_gifted_bars", 0)) >= 1 and float(p.get("ascetic_infuse_cd", 0.0)) <= 0.0:
				mem["intent"] = "ascetic_gifted_infuse"
				return {"use_gifted_bar": true}
			return {"interact": true}
		mem["intent"] = "move_decode"
		var nav_m := _nav_step(state, p, float(m["x"]), float(m["y"]), mem, 3, 4, Vector2i(-1, -1), 0.50)
		var dm_v: Vector2 = nav_m["dir"]
		return {"move_x": dm_v.x, "move_y": dm_v.y, "interact": bool(nav_m["interact"])}

	return {}

# 檢查「從 (px,py) 能否實際走到 (gx,gy) 所在格」：排除封死地下室等可站但不可達區域（否則 flee 錨點會落在牆內導致路徑為空、原地發呆）。
static func _tile_reach_open(state: Dictionary, px: float, py: float, gx: float, gy: float) -> bool:
	var size := _nav_size(state)
	var stx := clampi(int(floor(px)), 0, size.x - 1)
	var sty := clampi(int(floor(py)), 0, size.y - 1)
	var gtx := clampi(int(floor(gx)), 0, size.x - 1)
	var gty := clampi(int(floor(gy)), 0, size.y - 1)
	if _tile_cost(state, gtx, gty, 0, 0, Vector2i(-1, -1)) <= 0 and StationRules.map_tile_at(state, gtx, gty) != "P":
		return false
	if _tile_cost(state, stx, sty, 0, 0, Vector2i(-1, -1)) <= 0:
		var found := false
		for off in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]:
			var nx: int = stx + off.x
			var ny: int = sty + off.y
			if _tile_cost(state, nx, ny, 0, 0, Vector2i(-1, -1)) > 0 and _walk_los_clear(state, px, py, float(nx) + 0.5, float(ny) + 0.5):
				stx = nx
				sty = ny
				found = true
				break
		if not found:
			return false
	if stx == gtx and sty == gty:
		return true
	return not _compute_weighted_path(state, Vector2i(stx, sty), Vector2i(gtx, gty), 3, 4, Vector2i(-1, -1)).is_empty()

# 挑選高價值板窗拉點目標（優先指向背離裁決者的窗戶／立著的安全＆博弈板，讓追擊真正走進大房與板區！）
static func _pick_kite_anchor(state: Dictionary, px: float, py: float, rx: float, ry: float, wv_win_ready: bool = false, wv_pal_ready: bool = false) -> Vector2:
	var best_pt := Vector2(-1, -1)
	var best_sc := -9999.0
	var away := Vector2(px - rx, py - ry)
	if away.length() < 0.01:
		away = Vector2(1, 0)
	away = away.normalized()

	# 優先評估地圖上距離 1.2~16 格的窗戶與立起／已倒木板（主動進板窗蹭雙彈＋下板博弈，拒絕走直線白給！）
	var busy_machines: Array = []
	for bm in state["machines"]:
		if not bool(bm["done"]) and int(bm.get("workers", 0)) > 0:
			busy_machines.append(Vector2(float(bm["x"]), float(bm["y"])))
	var teammate_pts: Array = []
	for tm in StationRules.survivor_list(state):
		if str(tm["state"]) in ["healthy", "injured"] and _dist(px, py, float(tm["x"]), float(tm["y"])) > 0.3:
			teammate_pts.append(Vector2(float(tm["x"]), float(tm["y"])))
	var d_reg_now := _dist(px, py, rx, ry)
	for w in state["windows"]:
		var wx := float(w["x"]); var wy := float(w["y"])
		var dp := _dist(px, py, wx, wy)
		if dp < 1.2 or dp > 16.0:
			continue
		var dr := _dist(rx, ry, wx, wy)
		if dr < dp + 0.3:
			continue
		var orient: String = str(w.get("orient", "ew"))
		var side_pt := Vector2(wx + (1.0 if wx >= px else -1.0), wy) if orient == "ns" else Vector2(wx, wy + (1.0 if wy >= py else -1.0))
		if not StationRules.can_stand_state(state, side_pt.x, side_pt.y, 0.30):
			continue
		if d_reg_now < 5.5 and away.dot((side_pt - Vector2(px, py)).normalized()) < -0.30:
			continue
		var wv_b := 14.0 if wv_win_ready else 0.0
		var sc := dr * 1.05 - dp * 0.65 + (10.0 if dp <= 10.5 else 6.0) + wv_b
		for bmv in busy_machines:
			if side_pt.distance_to(bmv) < 7.5:
				sc -= 10.0 # 適度避開隊友修機區，但仍優先進窗蹭雙彈不走空地死路！
		for tmv in teammate_pts:
			if side_pt.distance_to(tmv) < 6.0:
				sc -= 7.0
		if sc > best_sc:
			best_sc = sc
			best_pt = side_pt

	for pal in state["pallets"]:
		var pstate: String = str(pal["state"])
		if pstate != "upright" and (pstate != "dropped" or not wv_pal_ready):
			continue
		var tx := float(pal["x"]); var ty := float(pal["y"])
		var dp2 := _dist(px, py, tx, ty)
		if dp2 < 1.2 or dp2 > 14.0:
			continue
		var dr2 := _dist(rx, ry, tx, ty)
		if dr2 < dp2 + 0.3:
			continue
		var pv := Vector2(tx, ty)
		if d_reg_now < 5.5 and away.dot((pv - Vector2(px, py)).normalized()) < -0.30:
			continue
		var tier_b := (14.0 if str(pal.get("tier", "")) == "safe" else (10.0 if str(pal.get("tier", "")) == "mindgame" else 4.0)) if pstate == "upright" else 13.0
		var sc2 := dr2 * 1.00 - dp2 * 0.65 + tier_b + (4.5 if dp2 <= 9.5 else 0.0)
		for bmv2 in busy_machines:
			if pv.distance_to(bmv2) < 7.5:
				sc2 -= 10.0
		for tmv2 in teammate_pts:
			if pv.distance_to(tmv2) < 6.0:
				sc2 -= 7.0
		if sc2 > best_sc:
			best_sc = sc2
			best_pt = pv

	# 備選：扇形遠離點（拉離外牆死角 margin=5.0，加入 ±118°/±150° 內繞脫角角度，避免被 clamp 到 (2.5,39.5)/(53.5,2.5)/(2.5,2.5) 死角落反覆撞牆！）
	var map_sz := _nav_size(state)
	var mw := float(map_sz.x)
	var mh := float(map_sz.y)
	for deg_off in [0.0, 38.0, -38.0, 76.0, -76.0, 118.0, -118.0, 150.0, -150.0]:
		var dir_c := away.rotated(deg_to_rad(deg_off))
		var cand := StationRules.Roles.find_safe_stand_pos(
			state,
			clampf(px + dir_c.x * 10.0, 5.0, mw - 5.0),
			clampf(py + dir_c.y * 10.0, 5.0, mh - 5.0),
			0.30
		)
		if cand.distance_to(Vector2(px, py)) < 3.5:
			continue
		if not _tile_reach_open(state, px, py, cand.x, cand.y):
			continue
		var sc3 := cand.distance_to(Vector2(rx, ry)) - absf(deg_off) * 0.035
		# 重罰四角死區：寧可沿內側邊路拉扯，也絕不自鎖在 6×6 外牆角落
		var near_x := (cand.x < 6.0 or cand.x > mw - 6.0)
		var near_y := (cand.y < 6.0 or cand.y > mh - 6.0)
		if near_x and near_y:
			sc3 -= 14.0
		elif near_x or near_y:
			sc3 -= 4.0
		for bmv3 in busy_machines:
			if cand.distance_to(bmv3) < 8.5:
				sc3 -= 16.0
		for tmv3 in teammate_pts:
			if cand.distance_to(tmv3) < 7.0:
				sc3 -= 10.0
		if sc3 > best_sc:
			best_sc = sc3
			best_pt = cand
	# 最終保險：任何入選錨點都必須真的走得到，否則視為「無有效拉點」讓 flee 改走直線逃逸。
	if best_pt.x >= 0.0 and not _tile_reach_open(state, px, py, best_pt.x, best_pt.y):
		return Vector2(-1, -1)
	return best_pt

static func _chair_has_staff(state: Dictionary, chair_id: String) -> bool:
	for stf in state.get("necro_staffs", []):
		if str(stf.get("target_chair_id", "")) == chair_id:
			return true
	return false

static func _should_rescue(state: Dictionary, me: Dictionary, ch: Dictionary) -> bool:
	var best_id := ""
	var bd := 9999.0
	for s in StationRules.survivor_list(state):
		if s["state"] != "healthy" and s["state"] != "injured":
			continue
		var d := _dist(float(s["x"]), float(s["y"]), float(ch["x"]), float(ch["y"]))
		var far_pen: float = 0.0 if d <= 22.0 else (d - 22.0) * 0.6
		var scid: String = str(s.get("char_id", ""))
		if scid == "revenant":
			d -= (14.0 if int(s.get("staff_charges", 0)) > 0 else 9.0)
		elif scid == "rockwall_guardian":
			d -= 6.5
		elif scid == "knight":
			d -= 4.0
		if StationTalents.has_major(s, "oath_guard") and not bool(s.get("oath_guard_used", false)):
			d -= 7.0 # 優先派手握【不屈誓約】的隊友去救人（遠距超過 22 格則自動讓位給近處隊友）
		d += far_pen
		if s["state"] == "injured":
			d += (3.0 if (scid == "revenant" and int(s.get("staff_charges", 0)) > 0) else 9.0)
		if bool(s.get("on_bastion", false)):
			d += 14.0
		if d < bd:
			bd = d
			best_id = str(s["id"])
	return best_id == str(me["id"])

static func _pick_machine(state: Dictionary, me: Dictionary, mem: Dictionary) -> Variant:
	var cur_id: String = str(mem.get("target_m", ""))
	if cur_id != "":
		for m in state["machines"]:
			if str(m["id"]) == cur_id and not bool(m["done"]):
				var zw_blocked := false
				for zw_c in state.get("zone_waves", []):
					if _dist(float(m["x"]), float(m["y"]), float(zw_c["x"]), float(zw_c["y"])) <= float(zw_c.get("radius", 2.9)) + 0.8:
						zw_blocked = true; break
				if not zw_blocked:
					return m
	var best = null
	var best_score := 9999.0
	var idx := int(str(me["id"]).substr(1)) - 1
	var early_dodge: bool = float(state["time"]) < 18.0
	var h_spawn_x: float = 28.0
	var h_spawn_y: float = 21.0
	var gd_m: Dictionary = state.get("grid_deploy", {})
	if early_dodge and gd_m.has("reg_cell"):
		var h_rc: Rect2i = StationRoles.cell_bounds(int(gd_m["reg_cell"]))
		h_spawn_x = float(h_rc.position.x) + float(h_rc.size.x) * 0.5
		h_spawn_y = float(h_rc.position.y) + float(h_rc.size.y) * 0.5
	else:
		early_dodge = false
	for i in range(state["machines"].size()):
		var m2: Dictionary = state["machines"][i]
		if bool(m2["done"]):
			continue
		var d := _dist(float(me["x"]), float(me["y"]), float(m2["x"]), float(m2["y"]))
		var score := d + float(absi((i % 4) - idx)) * 2.5
		# 玩家可見的合修減速與烈波封鎖：若已有別人在修（合修減速）或正在烈波內，改優先分路修別台！
		var other_workers: int = int(m2.get("workers", 0))
		if other_workers > 0 and int(state["machines_done"]) < int(state["config"]["machines_needed"]) - 1:
			score += float(other_workers) * 14.0
		for zw_c2 in state.get("zone_waves", []):
			if _dist(float(m2["x"]), float(m2["y"]), float(zw_c2["x"]), float(zw_c2["y"])) <= float(zw_c2.get("radius", 2.9)) + 0.8:
				# 烈波覆蓋的封印石等於被封鎖：必須壓倒「走近路／避合修／分路偏好」等一切加權（原本 +28 太小，
				# 會被 +14 合修懲罰與分路權重抵銷，導致破陣者逃出烈波圈後立刻又選回同一台機，在圈邊 2 拍來回抽搐）
				score += 400.0
		if early_dodge:
			var dm_h := _dist(h_spawn_x, h_spawn_y, float(m2["x"]), float(m2["y"]))
			if dm_h < 18.0:
				score += (18.0 - dm_h) * 1.4
		if score < best_score:
			best_score = score
			best = m2
	if best != null:
		mem["target_m"] = str(best["id"])
		if early_dodge and not bool(mem.get("logged_open_dodge", false)) and _dist(float(me["x"]), float(me["y"]), h_spawn_x, h_spawn_y) < 19.0:
			mem["logged_open_dodge"] = true
			StationRules.add_event(state, "director_note", "【開局避鬼】%s 預知裁決者來向，提前轉點遠離 %s！" % [str(me["name"]), str(best["id"])], {"x": me["x"], "y": me["y"]})
	return best

static func _nearest_chair_legacy(state: Dictionary, x: float, y: float) -> Variant:
	# pro 檔監管：優先掛在「遺產機（進度最高未完封印石）」旁邊的空封印尖刺，同時守人＋守機！
	var hot_m = null
	var hot_p := -1.0
	for m in state["machines"]:
		if not bool(m["done"]) and float(m["progress"]) > hot_p:
			hot_p = float(m["progress"])
			hot_m = m
	var best = null
	var best_sc := 9999.0
	for c in state["chairs"]:
		if c["occupant"] != null:
			continue
		var d := _dist(x, y, float(c["x"]), float(c["y"]))
		if d > 16.0:
			continue
		var sc := d
		if hot_m != null and hot_p > 12.0:
			var dm := _dist(float(c["x"]), float(c["y"]), float(hot_m["x"]), float(hot_m["y"]))
			sc += dm * 0.45 - minf(6.0, hot_p * 0.12)
		if bool(c.get("basement", false)) and d <= 13.0:
			sc -= 3.5
		if sc < best_sc:
			best_sc = sc
			best = c
	return best if best != null else _nearest_chair(state, x, y, false)

static func _nearest_chair(state: Dictionary, x: float, y: float, occupied: bool) -> Variant:
	var best = null
	var bd := 9999.0
	for c in state["chairs"]:
		if (c["occupant"] != null) != occupied:
			continue
		var d := _dist(x, y, float(c["x"]), float(c["y"]))
		var eff_d := d - (3.5 if (not occupied and bool(c.get("basement", false)) and d <= 13.0) else 0.0)
		if eff_d < bd:
			bd = eff_d
			best = c
	return best

static func _best_gate(state: Dictionary, x: float, y: float, rx: float, ry: float, split_busy: bool = false, my_id: String = "") -> Variant:
	var best = null
	var best_sc := 9999.0
	for g in state["gates"]:
		var d := _dist(x, y, float(g["x"]), float(g["y"]))
		var dr := _dist(rx, ry, float(g["x"]), float(g["y"]))
		var busy_pen := 0.0
		if split_busy and not bool(g["open"]):
			for os in StationRules.survivor_list(state):
				if str(os["id"]) != my_id and os.get("action", null) is Dictionary and str(os["action"].get("type", "")) == "gate" and str(os["action"].get("target_id", "")) == str(g["id"]):
					busy_pen = 26.0
					break
		var sc := d - (34.0 if bool(g["open"]) else 0.0) + (22.0 if dr < 12.0 else 0.0) + busy_pen
		if sc < best_sc:
			best_sc = sc
			best = g
	return best

static func _nearest_unburrowed_downed(state: Dictionary, x: float, y: float) -> Variant:
	var best = null
	var bd := 9999.0
	for s in StationRules.survivor_list(state):
		if str(s["state"]) == "downed" and not bool(s.get("burrowed", false)):
			var d := _dist(x, y, float(s["x"]), float(s["y"]))
			if d < bd:
				bd = d
				best = s
	return best

static func _build_team_board(state: Dictionary) -> Dictionary:
	# 共享破陣者語音報點白板（零作弊：僅整合破陣者自身已感知情報）
	var reg := StationRules.regulator_of(state)
	var rx := float(reg["x"])
	var ry := float(reg["y"])
	var surs := StationRules.survivor_list(state)
	var chased_id := ""
	var chased_d := 999.0
	var needs_heal: Array = []
	for s in surs:
		var sst: String = str(s["state"])
		if sst not in ["healthy", "injured", "downed"]:
			continue
		var sd := _dist(float(s["x"]), float(s["y"]), rx, ry)
		var tier := StationRules.classify_survivor_sight(state, reg, s)
		if sst in ["healthy", "injured"] and (tier == "clear" or (tier == "heartbeat" and sd < 8.5)):
			if sd < chased_d:
				chased_d = sd
				chased_id = str(s["id"])
		if sst == "downed" or (sst == "injured" and sd > 9.5):
			needs_heal.append(str(s["id"]))

	# 唯一救人位指派＋卡血救人（一掛先貪機，算準 ETA 能在 26.5s 前抵達才出發！）
	var rescuer_id := ""
	var rescue_go := true
	var occ_ch = _nearest_chair(state, rx, ry, true)
	if occ_ch != null and not _chair_has_staff(state, str(occ_ch["id"])):
		var cx := float(occ_ch["x"])
		var cy := float(occ_ch["y"])
		var occ_p := StationRules.get_player(state, str(occ_ch["occupant"]))
		var occ_ct: float = float(occ_p.get("chair_time", 0.0)) if not occ_p.is_empty() else 0.0
		var best_sc := 9999.0
		var best_d := 999.0
		for s2 in surs:
			if str(s2["state"]) not in ["healthy", "injured"]:
				continue
			if str(s2["id"]) == chased_id and chased_d < 7.0:
				continue # 被貼臉追擊的人不硬去搶救！
			var d2 := _dist(float(s2["x"]), float(s2["y"]), cx, cy)
			var sc2 := d2
			var cid2: String = str(s2.get("char_id", ""))
			if cid2 == "revenant":
				sc2 -= (14.0 if int(s2.get("staff_charges", 0)) > 0 else 9.0)
			elif cid2 == "rockwall_guardian":
				sc2 -= 6.5
			elif cid2 == "knight":
				sc2 -= 4.0
			if StationTalents.has_major(s2, "oath_guard") and not bool(s2.get("oath_guard_used", false)):
				sc2 -= 7.5
			# 重罰半血搶救（除非有活屍法杖），優先讓健康隊友救人！
			if str(s2["state"]) == "injured" and not (cid2 == "revenant" and int(s2.get("staff_charges", 0)) > 0):
				sc2 += 26.0
			if d2 > 22.0:
				sc2 += (d2 - 22.0) * 0.65
			if sc2 < best_sc:
				best_sc = sc2
				best_d = d2
				rescuer_id = str(s2["id"])
		if rescuer_id != "" and occ_ct < 30.0:
			var eta := best_d / 2.25 + 3.5
			rescue_go = (occ_ct >= 11.5) or (occ_ct + eta >= 26.5)

	# 騎士保鏢（OB）：修機位被追時，鄰近（<= 14 格）有精力的騎士主動支援擊退／扛刀！
	var ob_kid := ""
	var ob_tid := ""
	if chased_id != "":
		var cp := StationRules.get_player(state, chased_id)
		if not cp.is_empty() and str(cp.get("char_id", "")) in ["sage", "ascetic", "base_runner"]:
			var best_kd := 14.0
			for s3 in surs:
				if str(s3.get("char_id", "")) != "knight" or str(s3["id"]) == rescuer_id or str(s3["id"]) == chased_id:
					continue
				if str(s3["state"]) not in ["healthy", "injured"] or float(s3.get("stamina", 0.0)) < 1.0:
					continue
				var dk := _dist(float(s3["x"]), float(s3["y"]), float(cp["x"]), float(cp["y"]))
				if dk < best_kd:
					best_kd = dk
					ob_kid = str(s3["id"])
					ob_tid = chased_id

	return {
		"chased_id": chased_id,
		"rescuer_id": rescuer_id,
		"rescue_go": rescue_go,
		"needs_heal_ids": needs_heal,
		"ob_knight_id": ob_kid,
		"ob_target_id": ob_tid
	}

static func step_match(state: Dictionary, ctrls: Dictionary, dt: float = 1.0 / 60.0) -> void:
	var inputs := {}
	inputs["R"] = {} if bool(ctrls["R"].get("paused", false)) else step_regulator(state, ctrls["R"])
	var tb := _build_team_board(state)
	for s in StationRules.survivor_list(state):
		var sid: String = str(s["id"])
		if bool(ctrls[sid].get("paused", false)):
			inputs[sid] = {}
		else:
			ctrls[sid]["team_board"] = tb
			inputs[sid] = step_survivor(state, s, ctrls[sid])
	StationRules.step(state, inputs, dt)
