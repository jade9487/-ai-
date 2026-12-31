class_name StationRoles
extends RefCounted
## 階段二角色技能與 12 格（4×3）先後手區域選點模組
## - 12 格區域選點：將 56×42 地圖精準切為 4×3 共 12 格（每格 14×14），破陣者先選 4 格 → 裁決者後選 1 格
## - 統一 2.0 半格血量、0/1000/2500 三階威壓、IMMUNE_TO_SILENCE 白名單與全域 find_safe_stand_pos()
## - 首批 2 裁決者（波紋司、三頭犬）＋ 6 破陣者（活屍、磐岩衛士、騎士、基礎破陣者、風羽行者、賢者）
## - BO1 禁選：6 名破陣者池由裁決者禁用 2 名→4 名出戰；2 名裁決者池由破陣者禁用 1 名→1 名出戰（規則表 BO1_RULES 資料驅動）

const Talents := preload("res://scripts/talents.gd")
const GRID_COLS := 4
const GRID_ROWS := 3
const CELL_W := 14
const CELL_H := 14

const CELL_NAMES := [
	"A1 西北主屋", "B1 北西過渡", "C1 北東傳送", "D1 東北發電",
	"A2 西側貨櫃", "B2 中場左垣", "C2 中東夾道", "D2 東側殘垣",
	"A3 西南殘垣", "B3 南西傳送", "C3 南東過渡", "D3 東南廠房"
]

const IMMUNE_TO_SILENCE := [
	"basic_attack", "bind_carry", "pallet_break", "vault_gap",
	"passive_aura", "unstoppable_active", "field_art_guard"
]

const HUNTER_CATALOG := {
	"wave_warden": {
		"id": "wave_warden", "name": "波紋司", "tag": "氣功控場／二階回退",
		"speed": 2.37, "basic_damage": 1.0, "hit_recovery": 3.5,
		"desc": "氣功槽(2/3/3)｜Q 波動穿矮垣(1.0)｜R 烈波全圖自由選點封域(二階回退進度)｜F 爆波雙圈(1.0/0.5)"
	},
	"cerberus": {
		"id": "cerberus", "name": "三頭犬", "tag": "凝視滑模／1.5重刀",
		"speed": 2.42, "basic_damage": 1.5, "hit_recovery": 3.25,
		"desc": "常態移速2.42(放分頭時-10%)・普攻1.5(收勢3.25s)｜凝視充能→[Q] 滑模飛掠(0.5傷・擦刀3.25s無加速)｜[R] 瞄準落點放分頭封板(0.72格)｜[F] 頭與本體會合！"
	}
}

const SURVIVOR_CATALOG := {
	"revenant": {
		"id": "revenant", "name": "活屍", "tag": "輪椅強救／無限自癒",
		"decode_mul": 0.85, "presence_given_mul": 0.5, "heal_received_mul": 2.0,
		"desc": "解印-15%・存在感減半・受治2×・無限倒地自癒(每次-10%上限5層)｜Q 埋地20s｜R 不可破壞死靈法杖5s必救"
	},
	"rockwall_guardian": {
		"id": "rockwall_guardian", "name": "磐岩衛士", "tag": "踐踏擊退／土堡保人",
		"decode_mul": 0.75, "presence_given_mul": 1.0, "heal_received_mul": 1.0,
		"desc": "解印-25%｜Q 2層踐踏震退裁決者｜R 升起土堡免普攻(雙人2.2×加速崩塌・禁建於尖刺/傳送陣)"
	},
	"knight": {
		"id": "knight", "name": "騎士", "tag": "盾檔減傷／二連暈斷",
		"decode_mul": 0.85, "presence_given_mul": 1.0, "heal_received_mul": 1.0,
		"desc": "共用3格精力｜Q 盾檔壓傷至0.5(換對面收勢+40%)｜R 劍擊7s連中2刀暈2.6s並可震斷攝縛"
	},
	"base_runner": {
		"id": "base_runner", "name": "基礎破陣者", "tag": "標準均衡修機",
		"decode_mul": 1.0, "presence_given_mul": 1.0, "heal_received_mul": 1.0,
		"desc": "標準100%解印效率、無減益，適合作為4號位基準對照"
	},
	"gale_feather": {
		"id": "gale_feather", "name": "風羽行者", "tag": "旋風突進／無敵穿場",
		"decode_mul": 1.0, "presence_given_mul": 1.0, "heal_received_mul": 1.0,
		"desc": "標準100%解印｜Q 旋風突進：固定3層(不再生)，朝面向疾衝4.5格(0.33s全程無敵)，可穿裁決者與地面干擾圈；遇高垣/矮垣/倒板安全停於牆前｜4.5s段間CD＋0.15s落地收勢"
	},
	"sage": {
		"id": "sage", "name": "賢者", "tag": "自修律動／傳導減CD",
		"decode_mul": 1.0, "presence_given_mul": 1.0, "heal_received_mul": 1.0,
		"desc": "解印100%｜Q 自修律動：15s內解印130%(完整解印返還4s充能)｜R 傳導減CD：全圖隊友技能冷卻-35%(上限8s/地板3s，固定層數不回充)，30s內對同隊友遞減(½→免疫)｜充能上限2(開局1，每20s+1)，施放間隔6s｜翻越-12%、受擊加速僅1.5s"
	},
	"ascetic": {
		"id": "ascetic", "name": "苦行僧", "tag": "主修機／挨打灌機傳條",
		"decode_mul": 0.95, "presence_given_mul": 1.0, "heal_received_mul": 0.80,
		"desc": "起手解印95%(連續每10s+10%最高135%)・翻越-15%・受治-20%｜受擊依實傷累積苦行條(上限3)｜Q 耗1條0.6s直灌封印石+20%(受贈隊友F鍵+12%)｜R 3格內傳遞1條給隊友(倒地可用)"
	}
}

const HUNTER_ORDER := ["wave_warden", "cerberus"]
const SURVIVOR_ORDER := ["revenant", "rockwall_guardian", "knight", "gale_feather", "sage", "ascetic", "base_runner"]

# BO1 禁選規則表（6 名有技能破陣者進 BO1 池，裁決者禁 2→4 出戰；base_runner 保留作未選角保底）
const BO1_RULES := {
	"survivor_pool": ["revenant", "rockwall_guardian", "knight", "gale_feather", "sage", "ascetic"],
	"hunter_pool": ["wave_warden", "cerberus"],
	"hunter_bans_survivors": 2,
	"survivor_bans_hunters": 1,
	"field_survivors": 4,
	"field_hunters": 1
}

static func bo1_survivor_pool() -> Array:
	var pool: Array = []
	for sid in BO1_RULES["survivor_pool"]:
		var s: String = str(sid)
		if SURVIVOR_CATALOG.has(s) and not (s in pool):
			pool.append(s)
	return pool

static func bo1_hunter_pool() -> Array:
	var pool: Array = []
	for hid in BO1_RULES["hunter_pool"]:
		var h: String = str(hid)
		if HUNTER_CATALOG.has(h) and not (h in pool):
			pool.append(h)
	return pool

static func _shuffle_with_rng(arr: Array, rng: RandomNumberGenerator) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp

static func resolve_bo1_bans(seed_val: int, opts: Dictionary = {}) -> Dictionary:
	# BO1 禁選：6 名破陣者池 → 裁決者禁用 2 名 → 4 名出戰；2 名裁決者池 → 破陣者禁用 1 名 → 1 名出戰
	# 支援 opts.hunter_bans / opts.survivor_bans 指定（CLI 或回放重現）；未指定時以種子 + 受保護角色洗牌。
	# opts.protected_survivor / opts.protected_hunter：玩家選用角色不會被禁（僅影響洗牌路徑）。
	var s_pool: Array = bo1_survivor_pool()
	var h_pool: Array = bo1_hunter_pool()
	var need_s: int = int(BO1_RULES["field_survivors"])
	var need_h: int = int(BO1_RULES["field_hunters"])
	var n_hban: int = clampi(int(BO1_RULES["hunter_bans_survivors"]), 0, maxi(0, s_pool.size() - need_s))
	var n_sban: int = clampi(int(BO1_RULES["survivor_bans_hunters"]), 0, maxi(0, h_pool.size() - need_h))
	var prot_s: String = str(opts.get("protected_survivor", ""))
	if not (prot_s in s_pool):
		prot_s = ""
	var prot_h: String = str(opts.get("protected_hunter", ""))
	if not (prot_h in h_pool):
		prot_h = ""

	var rng := RandomNumberGenerator.new()
	rng.seed = int(seed_val) * 7919 + 104729

	var hb_in = opts.get("hunter_bans", null)
	var sb_in = opts.get("survivor_bans", null)
	var hb_explicit: Array = []
	var sb_explicit: Array = []
	if hb_in is Array:
		for x in hb_in:
			hb_explicit.append(str(x))
	if sb_in is Array:
		for x in sb_in:
			sb_explicit.append(str(x))

	# 1) 裁決者方：禁用 n_hban 名破陣者
	var hunter_bans: Array = []
	var hb_ok: bool = (hb_explicit.size() == n_hban)
	if hb_ok:
		var seen_hb := {}
		for sid in hb_explicit:
			if not (sid in s_pool) or seen_hb.has(sid):
				hb_ok = false
				break
			seen_hb[sid] = true
			hunter_bans.append(sid)
	if not hb_ok:
		hunter_bans.clear()
		var cand_s: Array = []
		for sid2 in s_pool:
			if str(sid2) != prot_s:
				cand_s.append(str(sid2))
		_shuffle_with_rng(cand_s, rng)
		for i in range(mini(n_hban, cand_s.size())):
			hunter_bans.append(str(cand_s[i]))

	# 2) 破陣者方：禁用 n_sban 名裁決者
	var survivor_bans: Array = []
	var sb_ok: bool = (sb_explicit.size() == n_sban)
	if sb_ok:
		var seen_sb := {}
		for hid in sb_explicit:
			if not (hid in h_pool) or seen_sb.has(hid):
				sb_ok = false
				break
			seen_sb[hid] = true
			survivor_bans.append(hid)
	if not sb_ok:
		survivor_bans.clear()
		var cand_h: Array = []
		for hid2 in h_pool:
			if str(hid2) != prot_h:
				cand_h.append(str(hid2))
		_shuffle_with_rng(cand_h, rng)
		for i in range(mini(n_sban, cand_h.size())):
			survivor_bans.append(str(cand_h[i]))

	# 3) 依池順序整理並輸出場上陣容
	var hb_sorted: Array = []
	for sid3 in s_pool:
		if sid3 in hunter_bans:
			hb_sorted.append(str(sid3))
	var sb_sorted: Array = []
	for hid3 in h_pool:
		if hid3 in survivor_bans:
			sb_sorted.append(str(hid3))
	var field_survs: Array = []
	for sid4 in s_pool:
		if not (sid4 in hb_sorted):
			field_survs.append(str(sid4))
	var field_hunts: Array = []
	for hid4 in h_pool:
		if not (hid4 in sb_sorted):
			field_hunts.append(str(hid4))
	# 受保護（玩家選用）的破陣者必須先置頂，再截取 4 人，避免 10 人池切片把玩家角色裁掉！
	if prot_s != "" and (prot_s in field_survs):
		field_survs.erase(prot_s)
		field_survs.push_front(prot_s)
	var out_survs: Array = field_survs.slice(0, need_s)
	var out_hunter: String = str(field_hunts[0]) if not field_hunts.is_empty() else str(h_pool[0])
	var ok_final: bool = (out_survs.size() == need_s) and (not (out_hunter in sb_sorted)) and (not out_hunter.is_empty())
	return {
		"rule": "bo1_v1",
		"seed": int(seed_val),
		"survivor_pool": s_pool,
		"hunter_pool": h_pool,
		"hunter_bans": hb_sorted,
		"survivor_bans": sb_sorted,
		"survivors": out_survs,
		"hunter": out_hunter,
		"banned_explicit": hb_in is Array or sb_in is Array,
		"valid": ok_final
	}

static func hunter_info(role_id: String) -> Dictionary:
	return HUNTER_CATALOG.get(role_id, HUNTER_CATALOG["wave_warden"])

static func survivor_info(role_id: String) -> Dictionary:
	return SURVIVOR_CATALOG.get(role_id, SURVIVOR_CATALOG["base_runner"])

# =====================================================================
# 12 格（4×3）先後手區域選點系統（每格精準 14×14）
# =====================================================================
static func cell_of_pos(x: float, y: float) -> int:
	var cx: int = clampi(int(floor(x / float(CELL_W))), 0, GRID_COLS - 1)
	var cy: int = clampi(int(floor(y / float(CELL_H))), 0, GRID_ROWS - 1)
	return cy * GRID_COLS + cx

static func cell_bounds(cell_idx: int) -> Rect2i:
	var cx: int = posmod(cell_idx, GRID_COLS)
	var cy: int = clampi(cell_idx / GRID_COLS, 0, GRID_ROWS - 1)
	return Rect2i(cx * CELL_W, cy * CELL_H, CELL_W, CELL_H)

static func cell_label(cell_idx: int) -> String:
	if cell_idx >= 0 and cell_idx < CELL_NAMES.size():
		return CELL_NAMES[cell_idx]
	return "Z%d" % cell_idx

static func _is_spawn_tile_legal(tx: int, ty: int) -> bool:
	if tx <= 1 or tx >= StationRules.W - 2 or ty <= 1 or ty >= StationRules.H - 2:
		return false
	if StationRules.tile_at(tx, ty) != ".":
		return false
	var cx: float = float(tx) + 0.5
	var cy: float = float(ty) + 0.5
	var r_sp: float = float(StationRules.CONFIG["radius"]) + 0.25
	# 嚴格排除所有牆角與 3D 實體物件（巨石／枯樹／斜向木柵／草堆／長桌），保持至少 0.45 格淨空，絕不貼牆或卡物件出生！
	if not StationRules.can_stand(cx, cy, r_sp):
		return false
	# 嚴禁刷在兩座主屋內部、兩座地下室、以及東北/西南死角危險板內側
	if tx >= 6 and tx <= 15 and ty >= 6 and ty <= 13:
		return false
	if tx >= 40 and tx <= 49 and ty >= 28 and ty <= 35:
		return false
	if StationRules.is_basement_nw(tx, ty) or StationRules.is_basement_se(tx, ty):
		return false
	if tx >= 51 and ty <= 3:
		return false
	if tx <= 5 and ty >= 37:
		return false
	# 至少 3 個相鄰開闊鄰格，絕不把人刷進窄縫或牆角！
	var adj := 0
	for off in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var nx: int = tx + off.x
		var ny: int = ty + off.y
		if StationRules.tile_at(nx, ny) == "." and StationRules.can_stand(float(nx) + 0.5, float(ny) + 0.5, r_sp):
			adj += 1
	return adj >= 3

static func get_cell_candidates(cell_idx: int) -> Array:
	StationRules.ensure_map()
	var rc := cell_bounds(cell_idx)
	var out: Array = []
	for ty in range(rc.position.y, rc.position.y + rc.size.y):
		for tx in range(rc.position.x, rc.position.x + rc.size.x):
			if _is_spawn_tile_legal(tx, ty):
				out.append(Vector2(float(tx) + 0.5, float(ty) + 0.5))
	return out

static func bot_pick_survivor_cells(seed_val: int, fixed_s1_cell: int = -1, surv_roles: Array = []) -> Array:
	# 職業級 12 格角色分工選點：
	# - 救人位（rockwall_guardian / revenant / knight）站中場 [5, 6] 支援全圖
	# - 遛鬼位（gale_feather）站交互點最多的強區角落 [0, 11, 4, 7]
	# - 修機位（sage / ascetic / base_runner）分開站安全邊角 [3, 8, 2, 1, 10, 9]，絕不互相干擾
	var chosen: Array = [-1, -1, -1, -1]
	var used: Array = []
	if fixed_s1_cell >= 0 and fixed_s1_cell < 12:
		chosen[0] = fixed_s1_cell
		used.append(fixed_s1_cell)
	var h: int = int(absi(seed_val * 2654435761))
	if surv_roles.size() >= 4:
		var mid_pref := [5, 6, 1, 2, 9, 10]
		var kite_pref := [0, 11, 4, 7]
		var dec_pref := [3, 8, 2, 1, 10, 9, 4, 7]
		# 依優先序：救人位→遛鬼位→修機位
		var order: Array = []
		for i in range(4):
			var rc := str(surv_roles[i])
			if rc in ["rockwall_guardian", "revenant", "knight"]:
				order.append(i)
		for i in range(4):
			if not (i in order) and str(surv_roles[i]) == "gale_feather":
				order.append(i)
		for i in range(4):
			if not (i in order):
				order.append(i)
		for idx in order:
			if chosen[idx] != -1:
				continue
			var rc2 := str(surv_roles[idx])
			var pool := mid_pref if (rc2 in ["rockwall_guardian", "revenant", "knight"]) else (kite_pref if rc2 == "gale_feather" else dec_pref)
			var best_c := -1
			var best_sc := -9999.0
			for pi in range(pool.size()):
				var cand: int = int(pool[(pi + (h % pool.size())) % pool.size()])
				if cand in used or get_cell_candidates(cand).is_empty():
					continue
				var cx := float(posmod(cand, GRID_COLS))
				var cy := float(cand / GRID_COLS)
				var min_d := 99.0
				for u in used:
					var ux := float(posmod(int(u), GRID_COLS))
					var uy := float(int(u) / GRID_COLS)
					min_d = minf(min_d, sqrt((cx - ux) * (cx - ux) + (cy - uy) * (cy - uy)))
				# 修機位額外拉開距離避免雙人同時被打斷；救人位優先搶正中 [5,6]
				var sc := (10.0 - float(pi) * 0.6) if (rc2 in ["rockwall_guardian", "revenant", "knight"]) else (min_d * 2.5 - float(pi) * 0.4)
				if sc > best_sc:
					best_sc = sc
					best_c = cand
			if best_c != -1:
				chosen[idx] = best_c
				used.append(best_c)
	# 保底補滿 4 個不重複合法格（涵蓋左/中/右與上下半場）
	var pools := [
		[5, 6, 1, 2],
		[0, 11, 4, 7],
		[3, 8, 9, 10],
		[0, 3, 8, 11]
	]
	for i in range(4):
		if chosen[i] != -1:
			continue
		var pool2: Array = pools[(i + (h % 4)) % 4]
		for k in range(pool2.size()):
			var cand2: int = int(pool2[(k + ((h >> (i * 3)) & 3)) % pool2.size()])
			if not (cand2 in used) and not get_cell_candidates(cand2).is_empty():
				chosen[i] = cand2
				used.append(cand2)
				break
		if chosen[i] == -1:
			for c in range(12):
				if not (c in used) and not get_cell_candidates(c).is_empty():
					chosen[i] = c
					used.append(c)
					break
	return chosen

static func bot_pick_hunter_cell(surv_cells: Array, seed_val: int) -> int:
	# 裁決者看到破陣者選定的 4 格後「後手反選」：貼近破陣者鄰格搶開局追擊節奏，絕不躲去角落孤立自己！
	var sum_x := 0.0
	var sum_y := 0.0
	for sc in surv_cells:
		var sci: int = int(sc)
		sum_x += float(posmod(sci, GRID_COLS))
		sum_y += float(sci / GRID_COLS)
	var avg_x: float = sum_x / maxf(1.0, float(surv_cells.size()))
	var avg_y: float = sum_y / maxf(1.0, float(surv_cells.size()))
	var best_cell := 5
	var best_score := -9999.0
	for c in range(12):
		if c in surv_cells:
			continue
		if get_cell_candidates(c).is_empty():
			continue
		var cx := float(posmod(c, GRID_COLS))
		var cy := float(c / GRID_COLS)
		var min_sd := 99.0
		var adj_cnt := 0
		for sc2 in surv_cells:
			var sc2i: int = int(sc2)
			var d2s := sqrt(pow(cx - float(posmod(sc2i, GRID_COLS)), 2.0) + pow(cy - float(sc2i / GRID_COLS), 2.0))
			min_sd = minf(min_sd, d2s)
			if d2s <= 1.45:
				adj_cnt += 1
		var d_cent := sqrt((cx - avg_x) * (cx - avg_x) + (cy - avg_y) * (cy - avg_y))
		# 優先選在破陣者正鄰格（min_sd <= 1.05）或斜鄰格（<= 1.45），重罰遠離人群的孤立角落！
		var chase_bonus := 3.0 if min_sd <= 1.05 else (1.5 if min_sd <= 1.45 else -3.0)
		var jitter := float(posmod(seed_val * 31 + c * 17, 11)) * 0.03
		var score := chase_bonus + float(adj_cnt) * 0.45 - d_cent * 0.25 + jitter
		if score > best_score:
			best_score = score
			best_cell = c
	return best_cell

static func resolve_grid_deploy(surv_cells: Array, hunter_cell: int, seed_val: int) -> Dictionary:
	StationRules.ensure_map()
	var scells: Array = []
	for s in surv_cells:
		var ci: int = clampi(int(s), 0, 11)
		if not (ci in scells):
			scells.append(ci)
	if scells.size() < 4:
		var fallback := bot_pick_survivor_cells(seed_val, scells[0] if scells.size() > 0 else -1)
		for f in fallback:
			if scells.size() >= 4:
				break
			if not (f in scells):
				scells.append(f)
	var hcell: int = clampi(hunter_cell, 0, 11)
	if hcell in scells or get_cell_candidates(hcell).is_empty():
		hcell = bot_pick_hunter_cell(scells, seed_val)

	var h_cands := get_cell_candidates(hcell)
	var h_pos: Vector2 = h_cands[posmod(int(absi(seed_val * 7 + hcell * 13)), h_cands.size())]
	var s_positions: Array = []
	for idx in range(4):
		var cands := get_cell_candidates(int(scells[idx]))
		var best_p: Vector2 = cands[0]
		var best_sc := -9999.0
		for j in range(cands.size()):
			var cp: Vector2 = cands[j]
			var sight: int = StationRules.trace_sight(h_pos.x, h_pos.y, cp.x, cp.y)
			var dh: float = cp.distance_to(h_pos)
			var los_bonus := 100.0 if sight >= StationRules.WALL_HIGH else (20.0 if sight == StationRules.WALL_HALF else -50.0)
			var dist_bonus := minf(dh, 26.0)
			var jitter := float(posmod(seed_val * 19 + idx * 37 + j * 11, 13)) * 0.05
			var sc := los_bonus + dist_bonus + jitter
			if sc > best_sc:
				best_sc = sc
				best_p = cp
		s_positions.append([best_p.x, best_p.y])

	var labels: Array = []
	for sc2 in scells:
		labels.append(cell_label(int(sc2)))
	return {
		"hunter": h_pos,
		"survivors": s_positions,
		"surv_cells": scells,
		"hunter_cell": hcell,
		"hunter_label": cell_label(hcell),
		"surv_labels": labels
	}

# =====================================================================
# 共用安全落點、威壓值與統一扣血／調息底層
# =====================================================================
static func find_safe_stand_pos(state: Dictionary, tx: float, ty: float, r: float = 0.30) -> Vector2:
	if StationRules.can_stand_state(state, tx, ty, r):
		return Vector2(tx, ty)
	var rings := [0.35, 0.70, 1.05, 1.45, 1.90, 2.50, 3.20]
	for rad in rings:
		for k in range(16):
			var ang := float(k) * (TAU / 16.0)
			var cx: float = tx + cos(ang) * float(rad)
			var cy: float = ty + sin(ang) * float(rad)
			if StationRules.can_stand_state(state, cx, cy, r):
				return Vector2(cx, cy)
	return Vector2(tx, ty)

# 逐小步貼牆安全擊退（每步 0.12 格檢查碰撞，遇牆立刻停在近側，絕不可能把人擊退穿牆到另一面！）
static func apply_knockback_wall_safe(state: Dictionary, actor: Dictionary, dir_x: float, dir_y: float, max_dist: float, r: float = 0.30) -> Vector2:
	var mag := sqrt(dir_x * dir_x + dir_y * dir_y)
	if mag < 1e-5 or max_dist <= 0.0:
		return Vector2(float(actor["x"]), float(actor["y"]))
	var ux := dir_x / mag
	var uy := dir_y / mag
	var cx: float = float(actor["x"])
	var cy: float = float(actor["y"])
	var steps := maxi(1, int(ceil(max_dist / 0.12)))
	var step_d := max_dist / float(steps)
	for _i in range(steps):
		var nx := cx + ux * step_d
		var ny := cy + uy * step_d
		if StationRules.can_stand_state(state, nx, ny, r):
			cx = nx; cy = ny
		elif absf(ux) > 1e-4 and StationRules.can_stand_state(state, cx + ux * step_d, cy, r):
			cx += ux * step_d
		elif absf(uy) > 1e-4 and StationRules.can_stand_state(state, cx, cy + uy * step_d, r):
			cy += uy * step_d
		else:
			break
	actor["x"] = cx
	actor["y"] = cy
	return Vector2(cx, cy)

static func add_presence(state: Dictionary, reg: Dictionary, raw_amount: float) -> void:
	if raw_amount <= 0.0:
		return
	var prev_tier: int = int(reg.get("presence_tier", 0))
	var pval: float = minf(2500.0, float(reg.get("presence", 0.0)) + raw_amount)
	reg["presence"] = pval
	var new_tier: int = 2 if pval >= 2500.0 else (1 if pval >= 1000.0 else 0)
	reg["presence_tier"] = new_tier
	if new_tier > prev_tier:
		# 波紋司升至一階起氣功槽上限 2 -> 3
		if str(reg.get("char_id", "")) == "wave_warden":
			reg["qi_max"] = 3.0
		var tier_zh := "一階解鎖" if new_tier == 1 else "二階質變！"
		StationRules.add_event(state, "presence_up", str(reg["name"]) + " 威壓達標：" + tier_zh, {"x": reg["x"], "y": reg["y"], "tier": new_tier})

static func apply_damage(state: Dictionary, reg: Dictionary, victim: Dictionary, amount: float, source: String, opts: Dictionary = {}) -> Dictionary:
	# 統一扣血入口（2.0 精確半格血量、騎士盾檔壓傷、活屍存在感減半、溢傷不多送威壓）
	var res := {"hit": false, "actual": 0.0, "downed": false, "shielded": false, "terror_shock": false}
	var st_v: String = str(victim["state"])
	if st_v != "healthy" and st_v != "injured":
		return res
	var bypass_invuln: bool = bool(opts.get("bypass_invuln", false))
	# 受擊／救援無敵，以及風羽行者【旋風突進】0.33s 全程無敵（普攻／波動／爆波／滑模飛掠等一律免疫）
	if not bypass_invuln and (float(victim.get("invuln", 0.0)) > 0.0 or float(victim.get("gale_dash_t", 0.0)) > 0.0):
		return res

	# 土堡高台豁免常態普攻與地面爆波震波（站於 2.1m 高石柱上，不受貼地衝擊命中！）
	var is_ground_hit: bool = (source == "basic_attack" or source == "burst_inner" or source == "burst_outer")
	if is_ground_hit and bool(victim.get("on_bastion", false)):
		StationRules.add_event(state, "bastion_block", str(victim["name"]) + " 憑【土堡高台】格擋了地面衝擊！", {"who": victim["id"], "x": victim["x"], "y": victim["y"]})
		return res

	var dmg: float = amount
	var is_aoe: bool = bool(opts.get("is_aoe", false))
	var allow_shock: bool = bool(opts.get("allow_terror_shock", false))
	var give_boost: bool = bool(opts.get("give_boost", true))

	# 騎士盾檔（僅擋普攻／直擊技能，不擋爆波等範圍技）：傷害結算少 0.5（1.0→0.5、1.5→1.0、0.5→0.0）、無受擊加速，裁決者仍吃完整擦刀硬直！
	if not is_aoe and float(victim.get("shield_t", 0.0)) > 0.0:
		dmg = maxf(0.0, amount - 0.5)
		victim["shield_t"] = 0.0
		res["shielded"] = true
		give_boost = false
		StationRules.add_event(state, "knight_shield", str(victim["name"]) + " 舉盾減傷 0.5（實傷 %.1f・無受擊加速・裁決者照常擦刀）" % dmg, {"who": victim["id"], "x": victim["x"], "y": victim["y"]})

	# 斷招重創（僅允許普攻且未開盾檔時）
	var terror_shock := false
	if allow_shock and not res["shielded"] and victim["action"] != null:
		var at: String = str(victim["action"]["type"])
		if at in ["decode", "gate", "rescue", "heal", "vault_window", "vault_pallet", "plant_staff", "infuse_machine"]:
			terror_shock = true
			dmg = float(victim.get("hp", 2.0))
			res["terror_shock"] = true

	var hp_before: float = float(victim.get("hp", 2.0))
	var og_on: bool = float(victim.get("oath_guard_t", 0.0)) > 0.0
	var actual: float = minf(hp_before, maxf(0.0, dmg))
	res["hit"] = true
	res["actual"] = actual

	# 苦行僧被動：受擊依實際傷害累積苦行能量條（上限 3.0）
	if str(victim.get("char_id", "")) == "ascetic" and actual > 0.0:
		victim["ascetic_bars"] = minf(3.0, float(victim.get("ascetic_bars", 0.0)) + actual)

	# 威壓值結算：搏命期間只要被打中就正常給監管威壓（對標第五人格，求生者不躲刀就是送存在感！）
	var pres_base: float = actual * 500.0
	var pres_mul: float = float(victim.get("presence_given_mul", 1.0))
	add_presence(state, reg, pres_base * pres_mul)

	var cfg: Dictionary = state["config"]
	# 化險為夷（搏命 20s 護盾）：期間傷害延後至 20s 結束瞬間統一扣血／倒地！
	if og_on:
		victim["oath_pending_dmg"] = minf(hp_before, float(victim.get("oath_pending_dmg", 0.0)) + actual)
		victim["heal_progress"] = 0.0
		if give_boost:
			victim["boost"] = float(cfg["hit_boost_time"])
			victim["invuln"] = float(cfg["hit_invuln"])
		StationRules.add_event(state, "oath_absorb", "【不屈誓約】%s 延遲結算 %.1f 傷害（累計 %.1f，護盾剩 %.0fs）" % [str(victim["name"]), actual, float(victim["oath_pending_dmg"]), float(victim["oath_guard_t"])], {"who": victim["id"], "x": victim["x"], "y": victim["y"]})
		return res

	var hp_after: float = maxf(0.0, hp_before - actual)
	# 精準量化到 0.5 格防浮點飄移
	hp_after = roundf(hp_after * 2.0) * 0.5
	victim["hp"] = hp_after
	victim["heal_progress"] = 0.0
	if hp_after <= 0.001:
		victim["hp"] = 0.0
		victim["state"] = "downed"
		victim["action"] = null
		victim["on_bastion"] = false
		res["downed"] = true
		state["stats"]["downs"] += 1
		if terror_shock:
			state["stats"]["terror_shocks"] += 1
			StationRules.add_event(state, "terror_shock", "斷招重創！" + str(victim["name"]) + " 直接倒地", {"who": victim["id"], "x": victim["x"], "y": victim["y"]})
		else:
			StationRules.add_event(state, "down", str(victim["name"]) + " 倒地（剩餘 0.0 血）", {"who": victim["id"], "x": victim["x"], "y": victim["y"]})
	else:
		victim["state"] = "injured"
		if give_boost:
			# 賢者脆皮代價：受擊加速縮短至 1.5s（一般角色吃 cfg.hit_boost_time）
			var boost_t: float = float(cfg["hit_boost_time"])
			if str(victim.get("char_id", "")) == "sage":
				boost_t = 1.5
			victim["boost"] = boost_t
			victim["invuln"] = float(cfg["hit_invuln"])
		if not res["shielded"]:
			StationRules.add_event(state, "hit", "%s 受創 -%.1f（剩餘 %.1f/2.0）" % [str(victim["name"]), actual, hp_after], {"who": victim["id"], "x": victim["x"], "y": victim["y"]})
	return res

# =====================================================================
# 初始化角色與全場技能狀態
# =====================================================================
static func init_match_role_state(state: Dictionary, opts: Dictionary) -> void:
	state["projectiles"] = []    # 波紋司直線波動
	state["zone_waves"] = []     # 波紋司烈波（上限 1 座）
	state["burst_waves"] = []    # 波紋司爆波延遲預警與爆發
	state["cerberus_heads"] = [] # 三頭犬合獵分頭（上限 1 顆）
	state["necro_staffs"] = []   # 活屍不可破壞死靈法杖
	state["bastions"] = []       # 磐岩衛士土堡（上限 1 座）
	state["stomp_fx"] = []       # 磐岩衛士踐踏持久衝擊波（供回放 100% 同步）

	var reg: Dictionary = StationRules.regulator_of(state)
	var h_id: String = str(opts.get("hunter_role", "wave_warden"))
	if not HUNTER_CATALOG.has(h_id):
		h_id = "wave_warden"
	var h_inf: Dictionary = hunter_info(h_id)
	reg["char_id"] = h_id
	reg["char_name"] = str(h_inf["name"])
	reg["name"] = str(h_inf["name"])
	reg["base_speed"] = float(h_inf["speed"])
	reg["basic_damage"] = float(h_inf["basic_damage"])
	reg["hit_recovery"] = float(h_inf["hit_recovery"])
	reg["presence"] = 0.0
	reg["presence_tier"] = 0
	reg["silence_t"] = 0.0
	reg["unstoppable_t"] = 0.0
	reg["knight_slash_hits"] = 0
	reg["knight_slash_t"] = 0.0
	reg["sage_slow_t"] = 0.0
	reg["knight_stun_immune_t"] = 0.0
	# 波紋司資源
	reg["qi"] = 2.0
	reg["qi_max"] = 2.0
	reg["wave_cd"] = 0.0
	reg["zone_wave_cd"] = 0.0
	reg["burst_cd"] = 0.0
	# 三頭犬資源（對標噩夢：凝視破陣者自動充能 → 滑模飛掠突進，零階 3 身位 / 二階 4 身位）
	reg["dash_cd"] = 0.0
	reg["mark_target"] = null
	reg["mark_progress"] = 0.0
	reg["mark_grace"] = 0.0
	reg["head_cd"] = 0.0
	Talents.init_hunter_trait(state, reg, opts)

	var default_survs: Array = ["base_runner", "base_runner", "base_runner", "base_runner"]
	var req_survs: Array = opts.get("survivor_roles", default_survs)
	var req_talents: Array = opts.get("survivor_talents", [])
	var slist := StationRules.survivor_list(state)
	for i in range(slist.size()):
		var s: Dictionary = slist[i]
		var s_id: String = str(req_survs[i]) if i < req_survs.size() else str(default_survs[i % default_survs.size()])
		if not SURVIVOR_CATALOG.has(s_id):
			s_id = "base_runner"
		var s_inf: Dictionary = survivor_info(s_id)
		s["char_id"] = s_id
		s["char_name"] = str(s_inf["name"])
		s["name"] = "%s(%s)" % [str(s["id"]), str(s_inf["name"])]
		s["hp"] = 2.0
		s["hp_max"] = 2.0
		s["decode_mul"] = float(s_inf["decode_mul"])
		s["presence_given_mul"] = float(s_inf["presence_given_mul"])
		s["heal_received_mul"] = float(s_inf["heal_received_mul"])
		s["on_bastion"] = false
		s["zone_kb_cd"] = 0.0
		# 活屍專屬欄位（與 state == "downed" 解耦！）
		s["burrowed"] = false
		s["burrow_t"] = 0.0
		s["burrow_charges"] = 2 if s_id == "revenant" else 0
		s["burrow_cd"] = 0.0
		s["staff_charges"] = 2 if s_id == "revenant" else 0
		s["staff_cd"] = 0.0
		s["self_revive_prog"] = 0.0
		s["self_revive_stacks"] = 0
		# 磐岩衛士專屬欄位（開局 1 層踐踏，每 45s 回 1 層）
		s["stomp_charges"] = 1.0 if s_id == "rockwall_guardian" else 0.0
		s["stomp_min_cd"] = 0.0
		s["bastion_cd"] = 0.0
		# 騎士專屬欄位
		s["stamina"] = 1.5 if s_id == "knight" else 0.0
		s["shield_t"] = 0.0
		s["shield_cd"] = 0.0
		s["slash_cd"] = 0.0
		# 風羽行者專屬欄位（固定 3 層不再生；0.33s 無敵突進 4.5 格；4.5s 段間 CD；0.15s 落地收勢）
		s["gale_charges"] = 3 if s_id == "gale_feather" else 0
		s["gale_cd"] = 0.0
		s["gale_dash_t"] = 0.0
		s["gale_dash_dx"] = 1.0
		s["gale_dash_dy"] = 0.0
		s["gale_land_t"] = 0.0
		# 賢者專屬欄位（律動充能上限 2／開局 1／每 20s +1；施放間隔 6s；自修律動 15s；傳導 30s 遞減紀錄）
		s["sage_charges"] = 1 if s_id == "sage" else 0
		s["sage_charge_t"] = 0.0
		s["sage_cast_cd"] = 0.0
		s["sage_self_t"] = 0.0
		s["sage_self_decoding"] = false
		s["sage_self_interrupted"] = false
		s["sage_link_log"] = {}
		# 苦行僧專屬與受贈條欄位
		s["ascetic_decode_acc"] = 0.0
		s["ascetic_stacks"] = 0
		s["ascetic_grace_t"] = 0.0
		s["ascetic_bars"] = 0.0
		s["ascetic_gifted_bars"] = 0
		s["ascetic_gifted_pct"] = 0.0
		s["ascetic_infuse_cd"] = 0.0
		s["ascetic_transfer_cd"] = 0.0
		# 足跡系統：步幅累積器（每滿 footprint_stride 落一枚）與左右腳序號
		s["fp_accum"] = 0.0
		s["fp_seq"] = 0
		var tp_id: String = str(req_talents[i]) if i < req_talents.size() else Talents.default_preset_for_role(s_id)
		Talents.init_survivor_talents(s, tp_id)

# =====================================================================
# 角色技能觸發（裁決者：skill1/2/3；破陣者：skill1/2）
# =====================================================================
static func handle_regulator_skills(state: Dictionary, reg: Dictionary, inp: Dictionary) -> void:
	if float(reg.get("silence_t", 0.0)) > 0.0:
		return
	if reg["carrying_id"] != null or reg["action"] != null or float(reg["recovery"]) > 0.0:
		return
	var cid: String = str(reg.get("char_id", "wave_warden"))
	var tier: int = int(reg.get("presence_tier", 0))
	if cid == "wave_warden":
		# Q / skill1: 波動（0.20s 俐落前搖 → 釋放 0.55s 後搖 → 命中 1.85s 收勢硬直）
		# 零/一階為 Lv.3 近距細波（3 身位 = 4.2 格・子彈判定 0.36）；二階質變為 Lv.5 高能巨波（12.0 格・0.88 寬刃）
		if bool(inp.get("skill1", false)) and float(reg["wave_cd"]) <= 0.0 and float(reg["qi"]) >= 1.0:
			reg["qi"] = float(reg["qi"]) - 1.0
			reg["wave_cd"] = 4.5
			var ang: float = float(reg["facing"])
			var w_lv: int = 5 if tier >= 2 else 3
			reg["action"] = {
				"type": "cast_wave",
				"progress": 0.0,
				"duration": 0.20,
				"aim": ang,
				"level": w_lv
			}
			StationRules.add_event(state, "skill_wave_cast", "波紋司蓄勢釋放【Lv.%d 波動】…" % w_lv, {"x": reg["x"], "y": reg["y"]})
			return
		# R / skill2: 烈波（一階解鎖，比照傳送只能鎖定視角內未完成封印石／二階通電可鎖傳送陣；0.50s 前搖＋0.55s 預警；小圈 2.05 格）
		if bool(inp.get("skill2", false)) and tier >= 1 and float(reg["zone_wave_cd"]) <= 0.0:
			var tgt: Dictionary = {}
			var explicit_id: String = str(inp.get("skill2_target_id", ""))
			if explicit_id != "":
				tgt = _find_zone_wave_target_by_id(state, explicit_id, tier >= 2)
			else:
				tgt = _pick_zone_wave_target(state, reg, tier >= 2)
			if not tgt.is_empty():
				reg["zone_wave_cd"] = 19.0
				reg["action"] = {
					"type": "cast_zone_wave",
					"progress": 0.0,
					"duration": 0.50,
					"target": tgt,
					"tier2": tier >= 2
				}
				StationRules.add_event(state, "skill_zone_cast", "波紋司引導【烈波】鎖定 %s…" % str(tgt["id"]), {"x": tgt["x"], "y": tgt["y"]})
				return
		# F / skill3: 爆波（二階解鎖，耗 2 格氣功，0.32s 蓄力前搖＋雙圈引爆＋0.70s 釋放後搖／1.65s 命中硬直！）
		if bool(inp.get("skill3", false)) and tier >= 2 and float(reg["burst_cd"]) <= 0.0 and float(reg["qi"]) >= 2.0:
			reg["qi"] = float(reg["qi"]) - 2.0
			reg["burst_cd"] = 13.0
			reg["action"] = {
				"type": "cast_burst",
				"progress": 0.0,
				"duration": 0.32
			}
			state["burst_waves"].append({
				"x": float(reg["x"]),
				"y": float(reg["y"]),
				"telegraph": 0.32,
				"telegraph_max": 0.32,
				"inner_r": 2.6,
				"outer_r": 5.0
			})
			StationRules.add_event(state, "skill_burst", "波紋司蓄勢引爆【爆波】！", {"x": reg["x"], "y": reg["y"]})
			return

	elif cid == "cerberus":
		# Q / skill1: 零階【凝視滑模突進】（對標噩夢：凝視破陣者充能滿 2.15s / 二階 1.35s 後發動滑模飛掠，
		# 零階 3 個身位(4.2格) / 二階 4 個身位(5.6格)，貼牆可滑模過拐角並造成 0.5 傷害＋小後搖 0.85s、無受擊加速）
		if bool(inp.get("skill1", false)) and float(reg["dash_cd"]) <= 0.0:
			var mk_id = reg["mark_target"]
			var need_mk: float = 1.35 if tier >= 2 else 2.15
			if mk_id != null and float(reg["mark_progress"]) >= need_mk:
				var mt := StationRules.get_player(state, str(mk_id))
				if not mt.is_empty() and (mt["state"] == "healthy" or mt["state"] == "injured"):
					_start_cerberus_lunge(state, reg, mt, tier >= 2)
					return
			# 尚未滿層時按 Q 可主動鎖定準心內的破陣者加速凝視對準
			var cand := _pick_cerberus_gaze_target(state, reg)
			if not cand.is_empty():
				if str(reg.get("mark_target", "")) != str(cand["id"]):
					reg["mark_target"] = cand["id"]
					reg["mark_progress"] = 0.15
					reg["mark_grace"] = 0.85
					StationRules.add_event(state, "skill_mark", "三頭犬凝視鎖定 %s！" % str(cand["name"]), {"x": cand["x"], "y": cand["y"]})
				return
		# R / skill2: 一階合獵（鎖定瞄準地點放分身卡位 7s，小圈 0.72 格剛剛好封板／窄口；若頭已在場則觸發【前撲撕咬 0.5】）
		if bool(inp.get("skill2", false)) and tier >= 1:
			if not state["cerberus_heads"].is_empty():
				_trigger_cerberus_head(state, reg, "lunge")
				return
			if float(reg["head_cd"]) <= 0.0:
				var ang2: float = float(inp.get("aim", reg["facing"]))
				var raw_px: float = float(reg["x"]) + cos(ang2) * 3.2
				var raw_py: float = float(reg["y"]) + sin(ang2) * 3.2
				var tpos_v: Variant = inp.get("skill2_target_pos", null)
				if tpos_v is Vector2:
					var tp_v: Vector2 = tpos_v
					var off_v := tp_v - Vector2(float(reg["x"]), float(reg["y"]))
					if off_v.length() > 10.0:
						off_v = off_v.normalized() * 10.0
					raw_px = float(reg["x"]) + off_v.x
					raw_py = float(reg["y"]) + off_v.y
					if off_v.length() > 0.05:
						ang2 = atan2(off_v.y, off_v.x)
				elif tpos_v is Dictionary and tpos_v.has("x") and tpos_v.has("y"):
					var off_d := Vector2(float(tpos_v["x"]) - float(reg["x"]), float(tpos_v["y"]) - float(reg["y"]))
					if off_d.length() > 10.0:
						off_d = off_d.normalized() * 10.0
					raw_px = float(reg["x"]) + off_d.x
					raw_py = float(reg["y"]) + off_d.y
					if off_d.length() > 0.05:
						ang2 = atan2(off_d.y, off_d.x)
				var pos2 := find_safe_stand_pos(state, raw_px, raw_py, 0.25)
				state["cerberus_heads"].clear()
				state["cerberus_heads"].append({
					"x": pos2.x, "y": pos2.y,
					"facing": ang2, "radius": 0.72, "t_left": 7.0
				})
				reg["head_cd"] = 8.5 if tier >= 2 else 12.0
				StationRules.add_event(state, "skill_head", "三頭犬瞄準放下【合獵卡位分頭】封板擋人（0.72 格）！", {"x": pos2.x, "y": pos2.y})
				return
		# F / skill3: 合獵會合（分頭與本體互相朝中點前進會合，夾擊途中目標！）
		if bool(inp.get("skill3", false)) and tier >= 1 and not state["cerberus_heads"].is_empty():
			if float(reg["stun_t"]) <= 0.0 and float(reg["recovery"]) <= 0.0:
				_trigger_cerberus_head(state, reg, "converge")
				return

static func set_recovery(reg: Dictionary, sec: float) -> void:
	if sec > float(reg.get("recovery", 0.0)):
		reg["recovery"] = sec
		reg["recovery_max"] = sec

static func release_zone_wave(state: Dictionary, reg: Dictionary, tgt: Dictionary, is_t2: bool) -> void:
	set_recovery(reg, 0.25)
	state["zone_waves"].clear()
	state["zone_waves"].append({
		"target_kind": str(tgt.get("kind", "machine")),
		"target_id": str(tgt.get("id", "M1")),
		"x": float(tgt["x"]),
		"y": float(tgt["y"]),
		"radius": 2.05,
		"telegraph": 0.55,
		"telegraph_max": 0.55,
		"t_left": 7.0 if is_t2 else 5.0,
		"tier2_regress": is_t2
	})
	var mode_txt := "【二階回退烈波】" if is_t2 else "【烈波】"
	StationRules.add_event(state, "skill_zone_wave", "波紋司對 %s 降下%s（0.55s 後生效）！" % [str(tgt.get("id", "封印石")), mode_txt], {"x": tgt["x"], "y": tgt["y"]})

static func release_wave_projectile(state: Dictionary, reg: Dictionary, ang: float, w_lv: int) -> void:
	# 零／一階 Lv.3：射程 4.2 格、彈速 9.0、半徑 0.34；二階 Lv.5：射程收短至 7.0 格、彈速 11.0、半徑 0.54（遇高牆即停、命中 1 人即消散無貫穿！）
	var is_lv5: bool = (w_lv >= 5)
	var spd: float = 11.0 if is_lv5 else 9.0
	var max_dist: float = 7.0 if is_lv5 else 4.2
	var hit_r: float = 0.54 if is_lv5 else 0.34
	set_recovery(reg, 0.25) # 技能施放短收手，與普攻擦刀完全隔開
	state["projectiles"].append({
		"kind": "wave",
		"level": 5 if is_lv5 else 3,
		"x": float(reg["x"]) + cos(ang) * 0.55,
		"y": float(reg["y"]) + sin(ang) * 0.55,
		"vx": cos(ang) * spd,
		"vy": sin(ang) * spd,
		"aim": ang,
		"dist_left": max_dist,
		"hit_r": hit_r,
		"hit_ids": []
	})
	StationRules.add_event(state, "skill_wave", "波紋司打出【Lv.%d 波動】" % (5 if is_lv5 else 3), {"x": reg["x"], "y": reg["y"]})

static func list_zone_wave_targets(state: Dictionary, allow_gates: bool) -> Array:
	var out: Array = []
	for m in state["machines"]:
		if not bool(m["done"]):
			out.append({"kind": "machine", "id": str(m["id"]), "label": str(m["label"]), "x": float(m["x"]), "y": float(m["y"]), "active": int(m["workers"]) > 0})
	if allow_gates and bool(state["gates_powered"]):
		for g in state["gates"]:
			if not bool(g["open"]):
				out.append({"kind": "gate", "id": str(g["id"]), "label": str(g["label"]), "x": float(g["x"]), "y": float(g["y"]), "active": float(g["ping"]) > 0.0})
	return out

static func _find_zone_wave_target_by_id(state: Dictionary, tid: String, allow_gates: bool) -> Dictionary:
	for t in list_zone_wave_targets(state, allow_gates):
		if str(t["id"]) == tid:
			return t
	return {}

static func _pick_zone_wave_target(state: Dictionary, reg: Dictionary, allow_gates: bool) -> Dictionary:
	var best: Dictionary = {}
	var best_sc := -9999.0
	var rx := float(reg["x"])
	var ry := float(reg["y"])
	var fvec := Vector2(cos(float(reg["facing"])), sin(float(reg["facing"])))
	for t in list_zone_wave_targets(state, allow_gates):
		var v := Vector2(float(t["x"]) - rx, float(t["y"]) - ry)
		var d := v.length()
		var align := fvec.dot(v.normalized()) if d > 0.1 else 1.0
		if align < 0.60:
			continue # 必須出現在監管者當前視角內（±53°）才能鎖定該電機／門！
		var act_bonus := 4.0 if bool(t.get("active", false)) else 0.0
		var sc := align * 2.0 + act_bonus - d * 0.04
		if sc > best_sc:
			best_sc = sc
			best = t
	return best

static func _pick_cerberus_gaze_target(state: Dictionary, reg: Dictionary) -> Dictionary:
	var best: Dictionary = {}
	var best_sc := 9999.0
	var rx: float = float(reg["x"])
	var ry: float = float(reg["y"])
	var facing: float = float(reg["facing"])
	var half_cone: float = deg_to_rad(60.0)
	for s in StationRules.survivor_list(state):
		if s["state"] != "healthy" and s["state"] != "injured":
			continue
		var d: float = StationRules._dist(rx, ry, float(s["x"]), float(s["y"]))
		if d > 15.0:
			continue
		var ang: float = atan2(float(s["y"]) - ry, float(s["x"]) - rx)
		var da: float = absf(StationRules._step_angle(facing, ang))
		if da > half_cone:
			continue
		if StationRules.trace_sight(rx, ry, float(s["x"]), float(s["y"])) >= StationRules.WALL_HIGH:
			continue
		var sc: float = d + da * 4.5
		if sc < best_sc:
			best_sc = sc
			best = s
	return best

static func _start_cerberus_lunge(state: Dictionary, reg: Dictionary, target: Dictionary, is_tier2: bool) -> void:
	# 零／一階：3 個身位（4.2 格）；二階：4 個身位（5.6 格）高速滑模飛掠突進！
	var reach: float = 5.6 if is_tier2 else 4.2
	var spd: float = 20.0 if is_tier2 else 18.0
	var dur: float = reach / spd
	var dx: float = float(target["x"]) - float(reg["x"])
	var dy: float = float(target["y"]) - float(reg["y"])
	var ang: float = atan2(dy, dx) if (dx * dx + dy * dy) > 1e-4 else float(reg["facing"])
	reg["facing"] = ang
	reg["mark_target"] = null
	reg["mark_progress"] = 0.0
	reg["mark_grace"] = 0.0
	reg["dash_cd"] = 2.8 if is_tier2 else 4.0
	reg["action"] = {
		"type": "cerberus_lunge",
		"target_id": str(target["id"]),
		"aim": ang,
		"speed": spd,
		"progress": 0.0,
		"duration": dur,
		"tier2": is_tier2
	}
	StationRules.add_event(state, "skill_dash", "三頭犬發動【%s滑模飛掠】！" % ("二階4身位" if is_tier2 else "3身位"), {"x": reg["x"], "y": reg["y"]})

static func step_cerberus_lunge(state: Dictionary, reg: Dictionary, act: Dictionary, dt: float) -> void:
	# 逐拍滑模飛掠：軟導引朝目標微轉向＋沿牆／板角切向滑模（絕不卡牆角也不穿牆！）
	var r: float = float(state["config"]["radius"])
	var ang: float = float(act.get("aim", reg["facing"]))
	var tid: String = str(act.get("target_id", ""))
	var target := StationRules.get_player(state, tid)
	if not target.is_empty() and target["state"] in ["healthy", "injured"]:
		var want_ang: float = atan2(float(target["y"]) - float(reg["y"]), float(target["x"]) - float(reg["x"]))
		var da: float = StationRules._step_angle(ang, want_ang)
		ang += clampf(da, -4.8 * dt, 4.8 * dt)
		act["aim"] = ang
	reg["facing"] = ang

	var spd: float = float(act.get("speed", 16.5))
	var sub_n := 4
	var sub_d: float = (spd * dt) / float(sub_n)
	var vx: float = cos(ang) * sub_d
	var vy: float = sin(ang) * sub_d
	for _i in range(sub_n):
		var cx: float = float(reg["x"])
		var cy: float = float(reg["y"])
		if StationRules.can_stand_state(state, cx + vx, cy + vy, r):
			reg["x"] = cx + vx
			reg["y"] = cy + vy
		else:
			# 真正滑模（Wall-Slide）：優先沿 X 或 Y 切線高速滑過牆面與轉角！
			var slid := false
			if absf(vx) > 1e-5 and StationRules.can_stand_state(state, cx + signf(vx) * sub_d * 0.92, cy, r):
				reg["x"] = cx + signf(vx) * sub_d * 0.92
				slid = true
			elif absf(vy) > 1e-5 and StationRules.can_stand_state(state, cx, cy + signf(vy) * sub_d * 0.92, r):
				reg["y"] = cy + signf(vy) * sub_d * 0.92
				slid = true
			elif absf(vx) > 1e-5 and StationRules.can_stand_state(state, cx + vx, cy, r):
				reg["x"] = cx + vx
				slid = true
			elif absf(vy) > 1e-5 and StationRules.can_stand_state(state, cx, cy + vy, r):
				reg["y"] = cy + vy
				slid = true
			else:
				# 頂到垂直轉角時，朝可通行側方向切線滑出（滑模過拐角！）
				var px_s: float = -sin(ang) * sub_d * 0.85
				var py_s: float = cos(ang) * sub_d * 0.85
				if StationRules.can_stand_state(state, cx + px_s, cy + py_s, r):
					reg["x"] = cx + px_s; reg["y"] = cy + py_s
					slid = true
				elif StationRules.can_stand_state(state, cx - px_s, cy - py_s, r):
					reg["x"] = cx - px_s; reg["y"] = cy - py_s
					slid = true
			if not slid:
				break
		# 命中結算（優先目標，亦會咬中突進路徑上的擋刀者，造成 0.5 傷：小後搖 0.85s、絕不吃擦刀、且不給破陣者受擊加速！）
		for s in StationRules.survivor_list(state):
			if s["state"] != "healthy" and s["state"] != "injured":
				continue
			if StationRules._dist(float(reg["x"]), float(reg["y"]), float(s["x"]), float(s["y"])) <= 1.24:
				var d_res := apply_damage(state, reg, s, 0.5, "cerberus_dash", {"allow_terror_shock": false, "give_boost": false})
				if bool(d_res["hit"]):
					set_recovery(reg, float(reg["hit_recovery"]))
					reg["action"] = null
					StationRules.add_event(state, "skill_dash_hit", "三頭犬【單首飛掠】撕咬命中 %s（-0.5・擦刀 %.2fs・無加速）！" % [str(s["name"]), float(reg["hit_recovery"])], {"x": s["x"], "y": s["y"]})
					return

	act["progress"] = float(act["progress"]) + dt
	if float(act["progress"]) >= float(act["duration"]):
		reg["action"] = null
		set_recovery(reg, 0.65)

static func _trigger_cerberus_head(state: Dictionary, reg: Dictionary, mode: String) -> void:
	if state["cerberus_heads"].is_empty():
		return
	var hd: Dictionary = state["cerberus_heads"][0]
	state["cerberus_heads"].clear() # 嚴格二擇一：觸發其一即消散！
	var hx: float = float(hd["x"])
	var hy: float = float(hd["y"])
	var ang: float = float(hd["facing"])
	var dmg: float = 0.5 if mode == "lunge" else 1.0
	var hit_any := false
	if mode == "lunge":
		# 分頭前撲自動鎖向 3.8 格內最近的破陣者，強化實戰封路／補刀手感
		var best_hd_d := 3.8
		for s0 in StationRules.survivor_list(state):
			if s0["state"] == "healthy" or s0["state"] == "injured":
				var d0 := StationRules._dist(hx, hy, float(s0["x"]), float(s0["y"]))
				if d0 < best_hd_d:
					best_hd_d = d0
					ang = atan2(float(s0["y"]) - hy, float(s0["x"]) - hx)
		var steps := 14
		for i in range(steps + 1):
			if i > 0:
				var nx := hx + cos(ang) * 0.25
				var ny := hy + sin(ang) * 0.25
				if not StationRules.can_stand_state(state, nx, ny, 0.28):
					break
				hx = nx; hy = ny
			for s in StationRules.survivor_list(state):
				if (s["state"] == "healthy" or s["state"] == "injured") and StationRules._dist(hx, hy, s["x"], s["y"]) <= 1.20:
					apply_damage(state, reg, s, dmg, "cerberus_lunge", {"allow_terror_shock": false})
					hit_any = true
					break
			if hit_any:
				break
		StationRules.add_event(state, "skill_head_lunge", "合獵分頭【前撲撕咬】" + ("命中 0.5！" if hit_any else "撲空消散"), {"x": hx, "y": hy})
	else:
		# F 會合：分頭與本體互相朝中點高速前進會合，夾擊途中目標（最高 1.0 傷害，絕不乘 1.5x）！
		var rx0: float = float(reg["x"])
		var ry0: float = float(reg["y"])
		var mid := Vector2((rx0 + hx) * 0.5, (ry0 + hy) * 0.5)
		var b_vec := mid - Vector2(rx0, ry0)
		var h_vec := mid - Vector2(hx, hy)
		var b_steps := mini(18, int(ceil(b_vec.length() / 0.25)))
		var h_steps := mini(18, int(ceil(h_vec.length() / 0.25)))
		var b_dir := b_vec.normalized() if b_vec.length() > 0.05 else Vector2.ZERO
		var h_dir := h_vec.normalized() if h_vec.length() > 0.05 else Vector2.ZERO
		var hit_ids_c: Array = []
		for i in range(maxi(b_steps, h_steps)):
			if i < b_steps and b_dir.length() > 0.05:
				var nbx := float(reg["x"]) + b_dir.x * 0.25
				var nby := float(reg["y"]) + b_dir.y * 0.25
				if StationRules.can_stand_state(state, nbx, nby, 0.28):
					reg["x"] = nbx; reg["y"] = nby
			if i < h_steps and h_dir.length() > 0.05:
				var nhx := hx + h_dir.x * 0.25
				var nhy := hy + h_dir.y * 0.25
				if StationRules.can_stand_state(state, nhx, nhy, 0.25):
					hx = nhx; hy = nhy
			for s in StationRules.survivor_list(state):
				if (s["state"] != "healthy" and s["state"] != "injured") or (s["id"] in hit_ids_c):
					continue
				if StationRules._dist(hx, hy, s["x"], s["y"]) <= 1.15 or StationRules._dist(float(reg["x"]), float(reg["y"]), s["x"], s["y"]) <= 1.15:
					hit_ids_c.append(s["id"])
					var d_res := apply_damage(state, reg, s, dmg, "cerberus_sync", {"allow_terror_shock": false})
					reg["recovery"] = float(reg["hit_recovery"]) * (0.60 if bool(d_res["shielded"]) else 1.0)
					hit_any = true
		if not hit_any:
			reg["recovery"] = 0.65
		StationRules.add_event(state, "skill_head_sync", "合獵【分頭會合】" + ("夾擊命中 1.0！（本體收勢）" if hit_any else "完成會合"), {"x": reg["x"], "y": reg["y"]})

static func handle_survivor_skills(state: Dictionary, p: Dictionary, inp: Dictionary) -> void:
	if Talents.try_use_phase_step(state, p, inp):
		return
	var cid: String = str(p.get("char_id", "base_runner"))
	var st_p: String = str(p["state"])
	# 通用：隊友持有苦行僧傳遞的苦行條時，於封印石旁按 F（或 base_runner 按 Q）灌注 +12%！
	var want_gifted: bool = bool(inp.get("use_gifted_bar", false)) or bool(inp.get("skill3", false)) or (cid == "base_runner" and bool(inp.get("skill1", false)))
	if want_gifted and int(p.get("ascetic_gifted_bars", 0)) >= 1 and float(p.get("ascetic_infuse_cd", 0.0)) <= 0.0 and (st_p == "healthy" or st_p == "injured") and not bool(p.get("on_bastion", false)):
		var g_act: Variant = p["action"]
		if (g_act == null or (g_act is Dictionary and str(g_act.get("type", "")) == "decode")) and not bool(state.get("gates_powered", false)):
			var gm = StationRules.find_machine_near(state, p)
			if gm != null:
				p["action"] = {"type": "infuse_machine", "target_id": gm["id"], "gifted": true, "progress": 0.0, "duration": 0.60}
				StationRules.add_event(state, "ascetic_infuse_cast", "%s 正使用受贈苦行條灌注 %s…" % [str(p["name"]), str(gm["id"])], {"who": p["id"], "x": p["x"], "y": p["y"]})
				return
	if cid == "revenant":
		# Q / skill1: 埋地賴場（倒地發動，最長 20s 不可攝縛；再按提前鑽出）
		if bool(inp.get("skill1", false)) and st_p == "downed":
			if bool(p.get("burrowed", false)):
				p["burrowed"] = false
				p["burrow_t"] = 0.0
				StationRules.add_event(state, "burrow_end", str(p["name"]) + " 主動鑽出地面", {"who": p["id"], "x": p["x"], "y": p["y"]})
			elif int(p["burrow_charges"]) > 0 and float(p["burrow_cd"]) <= 0.0:
				var is_first_burrow: bool = (int(p["burrow_charges"]) >= 2)
				p["burrow_charges"] = int(p["burrow_charges"]) - 1
				var b_dur: float = 20.0 if is_first_burrow else 10.0
				p["burrow_cd"] = 45.0
				p["burrowed"] = true
				p["burrow_t"] = b_dur
				StationRules.add_event(state, "burrow_start", "%s 發動【埋地賴場】%.0fs（第 %d 次・不可攝縛）" % [str(p["name"]), b_dur, 1 if is_first_burrow else 2], {"who": p["id"], "x": p["x"], "y": p["y"]})
			return
		# R / skill2: 死靈法杖（距被掛尖刺 3.5~9.0 格讀條 0.85s，插穩後不可破壞、5s 100% 必救！）
		if bool(inp.get("skill2", false)) and (st_p == "healthy" or st_p == "injured") and p["action"] == null:
			if int(p["staff_charges"]) > 0 and float(p["staff_cd"]) <= 0.0:
				var target_ch := _find_necro_staff_chair(state, p)
				if not target_ch.is_empty():
					p["action"] = {
						"type": "plant_staff",
						"target_chair_id": target_ch["id"],
						"target_occupant_id": target_ch["occupant"],
						"progress": 0.0,
						"duration": 0.85
					}
					StationRules.add_event(state, "staff_cast", str(p["name"]) + " 正在插下【死靈法杖】…", {"who": p["id"], "x": p["x"], "y": p["y"]})
					return

	elif cid == "rockwall_guardian":
		# Q / skill1: 踐踏（上限 2 層／開局 1 層，最小間隔 6.0s，每 45s 回 1 層；朝面向擊出「一直線 2 個求生身位 ≈ 2.6 格」地裂波，將線上裁決者緩慢平順擊退！）
		if bool(inp.get("skill1", false)) and (st_p == "healthy" or st_p == "injured") and p["action"] == null:
			if float(p["stomp_charges"]) >= 1.0 and float(p["stomp_min_cd"]) <= 0.0:
				p["stomp_charges"] = float(p["stomp_charges"]) - 1.0
				p["stomp_min_cd"] = 6.0
				var ang: float = float(inp.get("aim", p.get("facing", 0.0)))
				var dir_x := cos(ang)
				var dir_y := sin(ang)
				var line_len := 2.6 # 2 個求生者身位直線範圍
				var half_w := 0.85
				var reg: Dictionary = StationRules.regulator_of(state)
				var rel_x := float(reg["x"]) - float(p["x"])
				var rel_y := float(reg["y"]) - float(p["y"])
				var proj := rel_x * dir_x + rel_y * dir_y
				var perp := absf(rel_x * (-dir_y) + rel_y * dir_x)
				var pushed := false
				if proj >= -0.35 and proj <= line_len and perp <= half_w and float(reg.get("unstoppable_t", 0.0)) <= 0.0:
					var push_dist := 1.2 if reg["carrying_id"] != null else 2.6
					var push_dur := 0.48
					reg["stomp_push"] = {
						"dx": dir_x,
						"dy": dir_y,
						"spd": push_dist / push_dur,
						"t_left": push_dur
					}
					if reg["carrying_id"] == null:
						reg["recovery"] = maxf(float(reg["recovery"]), 0.55)
					pushed = true
				var sfx: Array = state.get("stomp_fx", [])
				sfx.append({"x": float(p["x"]), "y": float(p["y"]), "ang": ang, "len": line_len, "t_left": 0.75, "t_max": 0.75})
				state["stomp_fx"] = sfx
				StationRules.add_event(state, "skill_stomp", str(p["name"]) + " 發動【直線踐踏】" + ("緩慢震退裁決者！" if pushed else "震裂前方地面"), {"who": p["id"], "x": p["x"], "y": p["y"]})
				return
		# R / skill2: 土堡（全場上限 1 座，禁建於尖刺 3.5 格內或傳送陣 2.2 格內；再按提前落地）
		if bool(inp.get("skill2", false)) and (st_p == "healthy" or st_p == "injured") and p["action"] == null:
			if bool(p.get("on_bastion", false)):
				_dismount_bastion(state, p)
				return
			if float(p["bastion_cd"]) <= 0.0 and _can_build_bastion_at(state, float(p["x"]), float(p["y"])):
				state["bastions"].clear()
				var riders: Array = [p["id"]]
				p["on_bastion"] = true
				# 順帶拉起 1.4 格內 1 名站立隊友（最多 2 人，觸發 2.2× 加速崩塌）
				for ally in StationRules.survivor_list(state):
					if ally["id"] == p["id"]:
						continue
					if (ally["state"] == "healthy" or ally["state"] == "injured") and StationRules._dist(p["x"], p["y"], ally["x"], ally["y"]) <= 1.4:
						ally["on_bastion"] = true
						ally["x"] = p["x"]
						ally["y"] = p["y"]
						riders.append(ally["id"])
						break
				state["bastions"].append({
					"owner_id": p["id"],
					"x": float(p["x"]),
					"y": float(p["y"]),
					"t_left": 10.0,
					"riders": riders
				})
				p["bastion_cd"] = 24.0
				# 土堡升起附帶小擊退（2.6 格內推開 1.2 格，牆體安全截斷）
				var reg_b: Dictionary = StationRules.regulator_of(state)
				var db_r := StationRules._dist(p["x"], p["y"], reg_b["x"], reg_b["y"])
				if db_r <= 2.6 and float(reg_b.get("unstoppable_t", 0.0)) <= 0.0 and reg_b["carrying_id"] == null:
					var ang_b := atan2(float(reg_b["y"]) - float(p["y"]), float(reg_b["x"]) - float(p["x"])) if db_r > 1e-4 else 0.0
					apply_knockback_wall_safe(state, reg_b, cos(ang_b), sin(ang_b), 1.2, 0.30)
				StationRules.add_event(state, "skill_bastion", str(p["name"]) + " 升起【土堡】（單人10s＋小擊退・免疫常態普攻）！", {"who": p["id"], "x": p["x"], "y": p["y"]})
				return

	elif cid == "knight":
		# Q / skill1: 盾檔（耗 1 格精力，舉盾 2.0s，固定擋刀壓傷至 0.5 並加速對面擦刀 40%；監管可騙刀等 2s！）
		if bool(inp.get("skill1", false)) and (st_p == "healthy" or st_p == "injured") and p["action"] == null:
			if float(p["stamina"]) >= 1.0 and float(p["shield_cd"]) <= 0.0 and float(p["shield_t"]) <= 0.0:
				p["stamina"] = float(p["stamina"]) - 1.0
				p["shield_t"] = 2.0
				p["shield_cd"] = 5.0
				StationRules.add_event(state, "skill_shield", str(p["name"]) + " 舉起【盾檔】2.0s 準備扛刀！", {"who": p["id"], "x": p["x"], "y": p["y"]})
				return
		# R / skill2: 劍擊（耗 1 格精力，距離加長至 3.20 格但須背身／側背命中；7s 內連中 2 劍觸發 2.6s 暈眩）
		if bool(inp.get("skill2", false)) and (st_p == "healthy" or st_p == "injured") and p["action"] == null:
			if float(p["stamina"]) >= 1.0 and float(p["slash_cd"]) <= 0.0:
				p["stamina"] = float(p["stamina"]) - 1.0
				p["slash_cd"] = 2.2
				var reg2: Dictionary = StationRules.regulator_of(state)
				var d2 := StationRules._dist(p["x"], p["y"], reg2["x"], reg2["y"])
				var slash_ang := atan2(float(reg2["y"]) - float(p["y"]), float(reg2["x"]) - float(p["x"])) if d2 > 0.05 else float(p.get("facing", 0.0))
				p["slash_fx_t"] = 0.38
				p["slash_aim"] = slash_ang
				var hf := Vector2(cos(float(reg2.get("facing", 0.0))), sin(float(reg2.get("facing", 0.0))))
				var to_k := Vector2(float(p["x"]) - float(reg2["x"]), float(p["y"]) - float(reg2["y"]))
				var back_ok: bool = (to_k.length() < 0.01) or (hf.dot(to_k.normalized()) <= 0.25)
				var hit_r := false
				if d2 <= 3.20 and back_ok and StationRules.has_attack_los(state, float(p["x"]), float(p["y"]), float(reg2["x"]), float(reg2["y"])):
					hit_r = true
					if float(reg2.get("knight_stun_immune_t", 0.0)) > 0.0 or float(reg2.get("unstoppable_t", 0.0)) > 0.0:
						StationRules.add_event(state, "skill_slash", str(p["name"]) + " 【劍擊】命中（裁決者免暈保護中）", {"who": p["id"], "x": reg2["x"], "y": reg2["y"]})
					else:
						reg2["knight_slash_hits"] = int(reg2.get("knight_slash_hits", 0)) + 1
						reg2["knight_slash_t"] = 7.0
						if int(reg2["knight_slash_hits"]) >= 2:
							reg2["knight_slash_hits"] = 0
							reg2["knight_slash_t"] = 0.0
							reg2["stun_t"] = maxf(float(reg2["stun_t"]), 2.6)
							reg2["recovery"] = maxf(float(reg2["recovery"]), 2.6)
							reg2["action"] = null
							reg2["knight_stun_immune_t"] = 8.0
							if reg2["carrying_id"] != null:
								var freed := StationRules.get_player(state, str(reg2["carrying_id"]))
								if not freed.is_empty():
									var safe_f := find_safe_stand_pos(state, float(reg2["x"]), float(reg2["y"]), 0.30)
									freed["x"] = safe_f.x; freed["y"] = safe_f.y
									freed["state"] = "injured"
									freed["hp"] = 1.0
									freed["invuln"] = 2.0
									freed["boost"] = 1.8
								reg2["carrying_id"] = null
								StationRules.add_event(state, "knight_stun", str(p["name"]) + " 【二連劍擊】震暈裁決者並救下被攝縛隊友！", {"who": p["id"], "x": reg2["x"], "y": reg2["y"]})
							else:
								StationRules.add_event(state, "knight_stun", str(p["name"]) + " 【二連劍擊】暈眩裁決者 2.6s！", {"who": p["id"], "x": reg2["x"], "y": reg2["y"]})
						else:
							StationRules.add_event(state, "skill_slash", str(p["name"]) + " 【劍擊】命中第 1 劍（7s 內再中即暈）", {"who": p["id"], "x": reg2["x"], "y": reg2["y"]})
				if not hit_r:
					StationRules.add_event(state, "skill_slash_miss", str(p["name"]) + " 揮劍落空", {"who": p["id"], "x": p["x"], "y": p["y"]})
				return

	elif cid == "gale_feather":
		# Q / skill1：旋風突進（固定 3 層不自然回充；4.5 格/0.33s 全程無敵；4.5s 段間 CD；遇 '#'/'='/已倒封鎖板安全停於牆前）
		if bool(inp.get("skill1", false)) and (st_p == "healthy" or st_p == "injured") and p["action"] == null and not bool(p.get("on_bastion", false)):
			if int(p.get("gale_charges", 0)) > 0 and float(p.get("gale_cd", 0.0)) <= 0.0 and float(p.get("gale_dash_t", 0.0)) <= 0.0 and float(p.get("gale_land_t", 0.0)) <= 0.0:
				var dx_g: float = StationRules._num(inp.get("move_x", 0.0))
				var dy_g: float = StationRules._num(inp.get("move_y", 0.0))
				var mag_g: float = sqrt(dx_g * dx_g + dy_g * dy_g)
				if mag_g < 0.05:
					dx_g = cos(float(p.get("facing", 0.0)))
					dy_g = sin(float(p.get("facing", 0.0)))
					mag_g = 1.0
				p["gale_dash_dx"] = dx_g / mag_g
				p["gale_dash_dy"] = dy_g / mag_g
				p["facing"] = atan2(dy_g, dx_g)
				p["gale_charges"] = int(p["gale_charges"]) - 1
				p["gale_cd"] = 4.5
				p["gale_dash_t"] = 0.33
				p["gale_land_t"] = 0.0
				p["action"] = null # 打斷讀條（如解印）立即進入突進
				StationRules.add_event(state, "skill_gale_dash", "%s 發動【旋風突進】（剩 %d 層・0.33s 全程無敵）" % [str(p["name"]), int(p["gale_charges"])], {"who": p["id"], "x": p["x"], "y": p["y"]})
				return

	elif cid == "sage":
		# 律動抉擇：Q 自修律動（解印 130% 15s，可邊修邊開）；R 傳導減 CD（全圖指定在場隊友）
		if (st_p == "healthy" or st_p == "injured") and int(p.get("sage_charges", 0)) > 0 and float(p.get("sage_cast_cd", 0.0)) <= 0.0:
			var s_act: Variant = p["action"]
			var act_type_s: String = str(s_act.get("type", "")) if s_act is Dictionary else ""
			var act_ok_s: bool = (s_act == null)
			# Q / skill1：自修律動
			if bool(inp.get("skill1", false)) and (act_ok_s or act_type_s == "decode") and not bool(p.get("on_bastion", false)):
				p["sage_charges"] = int(p["sage_charges"]) - 1
				p["sage_cast_cd"] = 6.0
				p["sage_self_t"] = 15.0
				p["sage_self_decoding"] = (act_type_s == "decode")
				p["sage_self_interrupted"] = false
				StationRules.add_event(state, "skill_sage_rhythm", "%s 啟動【自修律動】：15s 內自身解印 +30%%（130%%）" % str(p["name"]), {"who": p["id"], "x": p["x"], "y": p["y"]})
				return
			# R / skill2：傳導減 CD
			if bool(inp.get("skill2", false)) and act_ok_s and not bool(p.get("on_bastion", false)):
				var tid_l: String = str(inp.get("skill2_target_id", ""))
				var tgt_l: Dictionary = {}
				if tid_l != "":
					if tid_l != str(p["id"]):
						tgt_l = StationRules.get_player(state, tid_l)
					if tgt_l.is_empty() or str(tgt_l.get("role", "")) != "survivor" or str(tgt_l["state"]) in ["escaped", "eliminated"]:
						StationRules.add_event(state, "skill_sage_link_fail", "%s【傳導減 CD】目標無效（需指定在場隊友）" % str(p["name"]), {"who": p["id"], "x": p["x"], "y": p["y"]})
						return
				else:
					tgt_l = _pick_sage_link_target(state, p)
					if tgt_l.is_empty():
						StationRules.add_event(state, "skill_sage_link_fail", "%s【傳導減 CD】沒有可縮減冷卻的隊友" % str(p["name"]), {"who": p["id"], "x": p["x"], "y": p["y"]})
						return
				var res_l: Dictionary = _apply_sage_link(state, p, tgt_l)
				if float(res_l.get("reduced", 0.0)) <= 0.0001:
					StationRules.add_event(state, "skill_sage_link_fail", "%s 對 %s【傳導減 CD】無效（無可縮減冷卻／30s 內已遞減或免疫）" % [str(p["name"]), str(tgt_l["name"])], {"who": p["id"], "x": p["x"], "y": p["y"]})
					return
				p["sage_charges"] = int(p["sage_charges"]) - 1
				p["sage_cast_cd"] = 6.0
				var log_map: Variant = p.get("sage_link_log", {})
				if not (log_map is Dictionary):
					log_map = {}
				var arr_l: Array = []
				var prev_l: Variant = log_map.get(str(tgt_l["id"]), [])
				if prev_l is Array:
					arr_l = prev_l
				arr_l.append(float(state["time"]))
				log_map[str(tgt_l["id"])] = arr_l
				p["sage_link_log"] = log_map
				StationRules.add_event(state, "skill_sage_link", "%s 對 %s 發動【傳導減 CD】：共縮減 %.1fs%s" % [
					str(p["name"]), str(tgt_l["name"]), float(res_l["reduced"]),
					"（30s 內第2次遞減）" if bool(res_l.get("diminished", false)) else ""],
					{"who": tgt_l["id"], "x": tgt_l["x"], "y": tgt_l["y"]})
				return
			# F / skill3：遲滯律動牌（監管靠近 <= 9.0 格時，將其移速減速至 30% 持續 2.0s！）
			if bool(inp.get("skill3", false)) and act_ok_s and not bool(p.get("on_bastion", false)):
				var reg_s: Dictionary = StationRules.regulator_of(state)
				if StationRules._dist(float(p["x"]), float(p["y"]), float(reg_s["x"]), float(reg_s["y"])) <= 9.0:
					p["sage_charges"] = int(p["sage_charges"]) - 1
					p["sage_cast_cd"] = 6.0
					reg_s["sage_slow_t"] = maxf(float(reg_s.get("sage_slow_t", 0.0)), 2.0)
					StationRules.add_event(state, "skill_sage_slow", "%s 打出【遲滯律動牌】：裁決者減速至 30%%（2.0s）！" % str(p["name"]), {"who": p["id"], "x": reg_s["x"], "y": reg_s["y"]})
					return

	elif cid == "ascetic":
		# Q / skill1：苦行灌注（耗 1 條、0.6s 讀條、封印石 +20%）
		if bool(inp.get("skill1", false)) and (st_p == "healthy" or st_p == "injured") and float(p.get("ascetic_bars", 0.0)) >= 1.0 and float(p.get("ascetic_infuse_cd", 0.0)) <= 0.0 and not bool(p.get("on_bastion", false)):
			var a_act: Variant = p["action"]
			if (a_act == null or (a_act is Dictionary and str(a_act.get("type", "")) == "decode")) and not bool(state.get("gates_powered", false)):
				var am = StationRules.find_machine_near(state, p)
				if am != null:
					p["action"] = {"type": "infuse_machine", "target_id": am["id"], "gifted": false, "progress": 0.0, "duration": 0.60}
					StationRules.add_event(state, "ascetic_infuse_cast", "%s 正在灌注苦行能量至 %s…" % [str(p["name"]), str(am["id"])], {"who": p["id"], "x": p["x"], "y": p["y"]})
					return
		# R / skill2：苦行傳遞（4.2 格內將持有業力一次傳給隊友：1/2/3 條 → 10%/30%/50%＝自身總量減 10%！）
		if bool(inp.get("skill2", false)) and (st_p in ["healthy", "injured", "downed"]) and float(p.get("ascetic_bars", 0.0)) >= 1.0 and float(p.get("ascetic_transfer_cd", 0.0)) <= 0.0:
			var best_al: Dictionary = {}
			var best_ad := 4.21
			for al in StationRules.survivor_list(state):
				if str(al["id"]) == str(p["id"]) or not (al["state"] in ["healthy", "injured"]):
					continue
				if float(al.get("ascetic_gifted_pct", 0.0)) >= 0.50:
					continue
				var ad := StationRules._dist(float(p["x"]), float(p["y"]), float(al["x"]), float(al["y"]))
				if ad < best_ad:
					best_ad = ad
					best_al = al
			if not best_al.is_empty():
				var held_n: int = clampi(int(floor(float(p.get("ascetic_bars", 0.0)) + 0.001)), 1, 3)
				var give_pct: float = maxf(0.10, float(held_n) * 0.20 - 0.10) # 1→10%, 2→30%, 3→50%
				p["ascetic_bars"] = maxf(0.0, float(p["ascetic_bars"]) - float(held_n))
				p["ascetic_transfer_cd"] = 2.0
				best_al["ascetic_gifted_bars"] = int(best_al.get("ascetic_gifted_bars", 0)) + 1
				best_al["ascetic_gifted_pct"] = minf(0.50, float(best_al.get("ascetic_gifted_pct", 0.0)) + give_pct)
				StationRules.add_event(state, "ascetic_transfer", "%s 將 %d 條業力傳遞給 %s（可灌注 +%.0f%%）！" % [str(p["name"]), held_n, str(best_al["name"]), give_pct * 100.0], {"who": best_al["id"], "x": best_al["x"], "y": best_al["y"]})
				return

static func _sage_reduce_one(old_v: float, factor: float, budget: float, floor_v: float = 3.0) -> Dictionary:
	if factor <= 0.0 or budget <= 0.0 or old_v <= floor_v + 0.0001:
		return {"new": old_v, "reduced": 0.0, "budget": budget}
	var want: float = minf(minf(old_v * 0.35 * factor, old_v - floor_v), budget)
	if want <= 0.0001:
		return {"new": old_v, "reduced": 0.0, "budget": budget}
	return {"new": old_v - want, "reduced": want, "budget": budget - want}

static func sage_link_window_count(p: Dictionary, ally_id: String, now_t: float) -> int:
	# 同一賢者對同一隊友的 30s 滑動窗口施放次數（自動修剪過期紀錄）
	var log_map: Variant = p.get("sage_link_log", {})
	if not (log_map is Dictionary):
		return 0
	var arr: Variant = log_map.get(ally_id, [])
	if not (arr is Array):
		return 0
	var kept: Array = []
	for ts in arr:
		if now_t - float(ts) < 30.0:
			kept.append(float(ts))
	log_map[ally_id] = kept
	p["sage_link_log"] = log_map
	return kept.size()

static func sage_link_factor(count_before: int) -> float:
	# 30s 內對同一隊友：第 1 次 100%（-35%/上限8s）、第 2 次 50%（-17.5%/上限4s）、第 3 次起免疫
	if count_before <= 0:
		return 1.0
	if count_before == 1:
		return 0.5
	return 0.0

static func _sage_reducible_cd_fields() -> Array:
	# 僅主動技能「剩餘冷卻」欄位；固定次數道具（burrow/staff/gale/sage charges）永不回充
	return ["burrow_cd", "staff_cd", "bastion_cd", "shield_cd", "slash_cd", "stomp_min_cd", "gale_cd", "sage_cast_cd"]

static func _sage_link_plan(ally: Dictionary, factor: float) -> Dictionary:
	# 計算對單一隊友的傳導方案（不直接修改）：35% 剩餘冷卻、單次上限 8s×factor、地板 3.0s；
	# 另可加速磐岩衛士踐踏／騎士精力的「下一層」充能進度（不補回已消耗層數）。
	var budget: float = 8.0 * factor
	var total := 0.0
	var changes: Dictionary = {}
	if factor <= 0.0:
		return {"total": 0.0, "changes": changes}
	for f in _sage_reducible_cd_fields():
		if not ally.has(f):
			continue
		var old_v: float = float(ally.get(f, 0.0))
		var r: Dictionary = _sage_reduce_one(old_v, factor, budget, 3.0)
		if float(r["reduced"]) > 0.0:
			changes[f] = float(r["new"])
			budget = float(r["budget"])
			total += float(r["reduced"])
	var cid_a: String = str(ally.get("char_id", ""))
	if budget > 0.001 and cid_a == "rockwall_guardian" and float(ally.get("stomp_charges", 0.0)) < 2.0:
		var sc: float = float(ally.get("stomp_charges", 0.0))
		var frac: float = sc - floorf(sc)
		var rem: float = (1.0 - frac) * 18.0
		var r2: Dictionary = _sage_reduce_one(rem, factor, budget, 3.0)
		if float(r2["reduced"]) > 0.0:
			changes["stomp_charges"] = minf(2.0, floorf(sc) + (1.0 - float(r2["new"]) / 18.0))
			budget = float(r2["budget"])
			total += float(r2["reduced"])
	elif budget > 0.001 and cid_a == "knight" and float(ally.get("stamina", 0.0)) < 3.0:
		var st_v: float = float(ally.get("stamina", 0.0))
		var frac_k: float = st_v - floorf(st_v)
		var rem_k: float = (1.0 - frac_k) * 14.0
		var r3: Dictionary = _sage_reduce_one(rem_k, factor, budget, 3.0)
		if float(r3["reduced"]) > 0.0:
			changes["stamina"] = minf(3.0, floorf(st_v) + (1.0 - float(r3["new"]) / 14.0))
			budget = float(r3["budget"])
			total += float(r3["reduced"])
	return {"total": total, "changes": changes}

static func _apply_sage_link(state: Dictionary, p: Dictionary, ally: Dictionary) -> Dictionary:
	var now_t: float = float(state["time"])
	var cnt: int = sage_link_window_count(p, str(ally["id"]), now_t)
	var factor: float = sage_link_factor(cnt)
	if factor <= 0.0:
		return {"reduced": 0.0, "diminished": false, "blocked": true, "count": cnt}
	var plan: Dictionary = _sage_link_plan(ally, factor)
	var changes: Dictionary = plan["changes"]
	for k in changes:
		ally[str(k)] = changes[k]
	return {"reduced": float(plan["total"]), "diminished": (cnt == 1 and float(plan["total"]) > 0.0), "blocked": false, "count": cnt}

static func _pick_sage_link_target(state: Dictionary, p: Dictionary) -> Dictionary:
	var now_t: float = float(state["time"])
	var best: Dictionary = {}
	var best_sc := 0.0
	for s in StationRules.survivor_list(state):
		if str(s["id"]) == str(p["id"]):
			continue
		if str(s["state"]) in ["escaped", "eliminated"]:
			continue
		var cnt: int = sage_link_window_count(p, str(s["id"]), now_t)
		var factor: float = sage_link_factor(cnt)
		if factor <= 0.0:
			continue
		var plan: Dictionary = _sage_link_plan(s, factor)
		var est: float = float(plan["total"])
		if est > best_sc + 0.0001:
			best_sc = est
			best = s
	return best

static func step_gale_dash(state: Dictionary, p: Dictionary, dt: float) -> void:
	# 旋風突進：13.5 格/秒 × 0.33s ≈ 4.5 格；每小步 ≤0.12 格檢查地形碰撞（只擋地形，不擋裁決者身體），
	# 遇 '#'/'=' 薄牆或已放倒封鎖板即安全停於牆前；結束進入 0.15s 落地收勢。
	var r: float = float(state["config"]["radius"])
	var dx: float = float(p.get("gale_dash_dx", 1.0))
	var dy: float = float(p.get("gale_dash_dy", 0.0))
	var move_d: float = 13.5 * dt
	var steps: int = maxi(1, int(ceil(move_d / 0.12)))
	var step_d: float = move_d / float(steps)
	var blocked := false
	for _i in range(steps):
		var cx: float = float(p["x"])
		var cy: float = float(p["y"])
		var nx: float = cx + dx * step_d
		var ny: float = cy + dy * step_d
		if StationRules.can_stand_state(state, nx, ny, r):
			p["x"] = nx
			p["y"] = ny
		else:
			blocked = true
			break
	p["facing"] = atan2(dy, dx)
	var left: float = float(p.get("gale_dash_t", 0.0)) - dt
	if blocked or left <= 0.00001:
		p["gale_dash_t"] = 0.0
		p["gale_land_t"] = 0.15
		if not StationRules.can_stand_state(state, float(p["x"]), float(p["y"]), r):
			var safe_g := find_safe_stand_pos(state, float(p["x"]), float(p["y"]), r)
			p["x"] = safe_g.x
			p["y"] = safe_g.y
		StationRules.add_event(state, "gale_dash_end", "%s 旋風突進%s" % [str(p["name"]), "遇阻安全落地" if blocked else "落地"], {"who": p["id"], "x": p["x"], "y": p["y"]})
	else:
		p["gale_dash_t"] = left

static func _find_necro_staff_chair(state: Dictionary, p: Dictionary) -> Dictionary:
	var best: Dictionary = {}
	var best_d := 999.0
	for c in state["chairs"]:
		if c["occupant"] == null:
			continue
		# 互斥檢查：該尖刺不可已綁定法杖
		var already := false
		for stf in state["necro_staffs"]:
			if str(stf["target_chair_id"]) == str(c["id"]):
				already = true
				break
		if already:
			continue
		var d := StationRules._dist(p["x"], p["y"], c["x"], c["y"])
		# 必須走到封印尖刺附近（<= 3.8 格內）才能插下死靈法杖！
		if d <= 3.8 and d < best_d:
			best_d = d
			best = c
	return best

static func _can_build_bastion_at(state: Dictionary, x: float, y: float) -> bool:
	for c in state["chairs"]:
		if StationRules._dist(x, y, c["x"], c["y"]) < 3.5:
			return false
	for g in state["gates"]:
		if StationRules._dist(x, y, g["x"], g["y"]) < 2.2:
			return false
	return true

static func _dismount_bastion(state: Dictionary, p: Dictionary) -> void:
	for bi in range(state["bastions"].size() - 1, -1, -1):
		var b: Dictionary = state["bastions"][bi]
		var riders: Array = b["riders"]
		if p["id"] in riders:
			riders.erase(p["id"])
			p["on_bastion"] = false
			var safe := find_safe_stand_pos(state, float(b["x"]) + cos(float(p["facing"])) * 1.1, float(b["y"]) + sin(float(p["facing"])) * 1.1, 0.30)
			p["x"] = safe.x; p["y"] = safe.y
			if str(b["owner_id"]) == str(p["id"]) or riders.is_empty():
				for rid in riders:
					var rp := StationRules.get_player(state, str(rid))
					if not rp.is_empty():
						rp["on_bastion"] = false
						var rs := find_safe_stand_pos(state, float(b["x"]), float(b["y"]), 0.30)
						rp["x"] = rs.x; rp["y"] = rs.y
				state["bastions"].remove_at(bi)
			return

# =====================================================================
# 每拍更新全場技能冷卻、彈道、烈波、爆波、分頭、死靈法杖、土堡與活屍自癒
# =====================================================================
static func step_roles(state: Dictionary, dt: float) -> void:
	Talents.step_all(state, dt)
	var reg: Dictionary = StationRules.regulator_of(state)
	# 裁決者冷卻與資源
	reg["silence_t"] = maxf(0.0, float(reg.get("silence_t", 0.0)) - dt)
	reg["unstoppable_t"] = maxf(0.0, float(reg.get("unstoppable_t", 0.0)) - dt)
	# 磐岩衛士【直線踐踏】緩慢平順擊退結算（逐拍貼牆安全推動，絕不瞬間跳動或穿牆！）
	var sp_d: Variant = reg.get("stomp_push", null)
	if sp_d is Dictionary:
		var spd_p: float = float(sp_d["spd"])
		var dest_sp := apply_knockback_wall_safe(state, reg, float(sp_d["dx"]), float(sp_d["dy"]), spd_p * dt, 0.30)
		if reg["carrying_id"] != null:
			var car_sp := StationRules.get_player(state, str(reg["carrying_id"]))
			if not car_sp.is_empty():
				car_sp["x"] = dest_sp.x
				car_sp["y"] = dest_sp.y
		sp_d["t_left"] = float(sp_d["t_left"]) - dt
		if float(sp_d["t_left"]) <= 0.0:
			reg["stomp_push"] = null
	reg["knight_stun_immune_t"] = maxf(0.0, float(reg.get("knight_stun_immune_t", 0.0)) - dt)
	if float(reg.get("knight_slash_t", 0.0)) > 0.0:
		reg["knight_slash_t"] = maxf(0.0, float(reg["knight_slash_t"]) - dt)
		if float(reg["knight_slash_t"]) <= 0.0:
			reg["knight_slash_hits"] = 0
	reg["sage_slow_t"] = maxf(0.0, float(reg.get("sage_slow_t", 0.0)) - dt)
	reg["wave_cd"] = maxf(0.0, float(reg.get("wave_cd", 0.0)) - dt)
	reg["zone_wave_cd"] = maxf(0.0, float(reg.get("zone_wave_cd", 0.0)) - dt)
	reg["burst_cd"] = maxf(0.0, float(reg.get("burst_cd", 0.0)) - dt)
	reg["dash_cd"] = maxf(0.0, float(reg.get("dash_cd", 0.0)) - dt)
	reg["head_cd"] = maxf(0.0, float(reg.get("head_cd", 0.0)) - dt)
	if str(reg.get("char_id", "")) == "wave_warden":
		var qmax: float = float(reg.get("qi_max", 2.0))
		var q_sec: float = 12.5 if int(reg.get("presence_tier", 0)) >= 2 else 14.5
		reg["qi"] = minf(qmax, float(reg.get("qi", 2.0)) + dt / q_sec)
	# 三頭犬【凝視自動充能】（對標噩夢：視線錐 ±60° 內 15 格無高牆遮蔽即自動鎖定，零階 2.15s / 二階 1.35s）
	if str(reg.get("char_id", "")) == "cerberus":
		var is_lunging: bool = (reg.get("action", null) is Dictionary and str(reg["action"].get("type", "")) == "cerberus_lunge")
		if reg["carrying_id"] != null or is_lunging:
			pass
		else:
			var cap_mk: float = 1.35 if int(reg.get("presence_tier", 0)) >= 2 else 2.15
			var cur_id = reg.get("mark_target", null)
			var cur_ok := false
			if cur_id != null:
				var mt := StationRules.get_player(state, str(cur_id))
				if not mt.is_empty() and (mt["state"] == "healthy" or mt["state"] == "injured"):
					var d_mk := StationRules._dist(float(reg["x"]), float(reg["y"]), float(mt["x"]), float(mt["y"]))
					var ang_mk := atan2(float(mt["y"]) - float(reg["y"]), float(mt["x"]) - float(reg["x"]))
					var da_mk := absf(StationRules._step_angle(float(reg["facing"]), ang_mk))
					var sight_mk := StationRules.trace_sight(float(reg["x"]), float(reg["y"]), float(mt["x"]), float(mt["y"]))
					var cone_ok := da_mk <= deg_to_rad(64.0 if float(reg["mark_progress"]) >= cap_mk else 60.0)
					if d_mk <= 15.5 and cone_ok and sight_mk < StationRules.WALL_HIGH:
						cur_ok = true
						reg["mark_progress"] = minf(cap_mk, float(reg["mark_progress"]) + dt)
						reg["mark_grace"] = 1.05 if float(reg["mark_progress"]) >= cap_mk else 0.85
			if not cur_ok:
				var new_cand := _pick_cerberus_gaze_target(state, reg)
				if not new_cand.is_empty() and float(reg.get("mark_progress", 0.0)) < cap_mk:
					reg["mark_target"] = new_cand["id"]
					reg["mark_progress"] = minf(cap_mk, dt)
					reg["mark_grace"] = 0.85
				elif cur_id != null:
					reg["mark_grace"] = maxf(0.0, float(reg.get("mark_grace", 0.0)) - dt)
					if float(reg["mark_grace"]) <= 0.0:
						reg["mark_target"] = null
						reg["mark_progress"] = 0.0

	# 破陣者冷卻、精力、充能與活屍自癒／埋地結算
	for s in StationRules.survivor_list(state):
		s["zone_kb_cd"] = maxf(0.0, float(s.get("zone_kb_cd", 0.0)) - dt)
		s["burrow_cd"] = maxf(0.0, float(s.get("burrow_cd", 0.0)) - dt)
		s["staff_cd"] = maxf(0.0, float(s.get("staff_cd", 0.0)) - dt)
		s["stomp_min_cd"] = maxf(0.0, float(s.get("stomp_min_cd", 0.0)) - dt)
		s["bastion_cd"] = maxf(0.0, float(s.get("bastion_cd", 0.0)) - dt)
		s["shield_t"] = maxf(0.0, float(s.get("shield_t", 0.0)) - dt)
		s["shield_cd"] = maxf(0.0, float(s.get("shield_cd", 0.0)) - dt)
		s["slash_cd"] = maxf(0.0, float(s.get("slash_cd", 0.0)) - dt)
		s["slash_fx_t"] = maxf(0.0, float(s.get("slash_fx_t", 0.0)) - dt)
		s["gale_cd"] = maxf(0.0, float(s.get("gale_cd", 0.0)) - dt)
		s["sage_cast_cd"] = maxf(0.0, float(s.get("sage_cast_cd", 0.0)) - dt)
		s["ascetic_infuse_cd"] = maxf(0.0, float(s.get("ascetic_infuse_cd", 0.0)) - dt)
		s["ascetic_transfer_cd"] = maxf(0.0, float(s.get("ascetic_transfer_cd", 0.0)) - dt)
		if str(s.get("char_id", "")) == "ascetic":
			var a_act_s: Variant = s.get("action", null)
			var is_dec_a: bool = (a_act_s is Dictionary and str(a_act_s.get("type", "")) == "decode")
			if is_dec_a and str(s["state"]) in ["healthy", "injured"]:
				s["ascetic_grace_t"] = 5.0
				if int(s.get("ascetic_stacks", 0)) < 4:
					s["ascetic_decode_acc"] = float(s.get("ascetic_decode_acc", 0.0)) + dt
					if float(s["ascetic_decode_acc"]) >= 10.0:
						s["ascetic_decode_acc"] = float(s["ascetic_decode_acc"]) - 10.0
						s["ascetic_stacks"] = mini(4, int(s.get("ascetic_stacks", 0)) + 1)
			else:
				if int(s.get("ascetic_stacks", 0)) > 0:
					if float(s.get("ascetic_grace_t", 0.0)) > 0.0:
						s["ascetic_grace_t"] = maxf(0.0, float(s["ascetic_grace_t"]) - dt)
					else:
						s["ascetic_decode_acc"] = float(s.get("ascetic_decode_acc", 0.0)) + dt
						if float(s["ascetic_decode_acc"]) >= 8.0:
							s["ascetic_decode_acc"] = 0.0
							s["ascetic_stacks"] = maxi(0, int(s.get("ascetic_stacks", 0)) - 1)
				else:
					s["ascetic_decode_acc"] = 0.0
		if str(s.get("char_id", "")) == "rockwall_guardian":
			s["stomp_charges"] = minf(2.0, float(s.get("stomp_charges", 0.0)) + dt / 45.0)
		elif str(s.get("char_id", "")) == "knight":
			s["stamina"] = minf(3.0, float(s.get("stamina", 0.0)) + dt / 30.0)
		elif str(s.get("char_id", "")) == "gale_feather":
			# 風羽行者：固定 3 層不自然回充（交完即真空，只能靠段間冷卻 gale_cd 與走位）
			# 僅在倒地／被牽／上椅／出局時強制中斷突進與收勢；突進中（healthy/injured）不得清除 gale_dash_t
			if str(s.get("state", "")) not in ["healthy", "injured"]:
				s["gale_dash_t"] = 0.0
				s["gale_land_t"] = 0.0
		elif str(s.get("char_id", "")) == "sage":
			# 賢者：律動充能上限 2、每 20s +1；自修律動 15s 計時與「完整解印返還 4s 充能」
			if int(s.get("sage_charges", 0)) < 2:
				s["sage_charge_t"] = float(s.get("sage_charge_t", 0.0)) + dt
				if float(s["sage_charge_t"]) >= 20.0:
					s["sage_charge_t"] = float(s["sage_charge_t"]) - 20.0
					s["sage_charges"] = mini(2, int(s.get("sage_charges", 0)) + 1)
					StationRules.add_event(state, "sage_charge", "%s 律動充能 +1（目前 %d/2）" % [str(s["name"]), int(s["sage_charges"])], {"who": s["id"], "x": s["x"], "y": s["y"]})
			else:
				s["sage_charge_t"] = 0.0
			if float(s.get("sage_self_t", 0.0)) > 0.0:
				var s_act_r: Variant = s.get("action", null)
				var is_dec_r: bool = (s_act_r is Dictionary and str(s_act_r.get("type", "")) == "decode")
				if is_dec_r:
					s["sage_self_decoding"] = true
				elif bool(s.get("sage_self_decoding", false)):
					s["sage_self_interrupted"] = true
				s["sage_self_t"] = maxf(0.0, float(s["sage_self_t"]) - dt)
				if float(s["sage_self_t"]) <= 0.00001:
					var s_act_e: Variant = s.get("action", null)
					var end_dec: bool = (s_act_e is Dictionary and str(s_act_e.get("type", "")) == "decode")
					if bool(s.get("sage_self_decoding", false)) and not bool(s.get("sage_self_interrupted", false)) and end_dec and str(s.get("state", "")) in ["healthy", "injured"]:
						if int(s.get("sage_charges", 0)) < 2:
							s["sage_charge_t"] = minf(19.999, float(s.get("sage_charge_t", 0.0)) + 4.0)
						StationRules.add_event(state, "skill_sage_refund", "%s 完整解印律動，返還 4.0s 律動充能" % str(s["name"]), {"who": s["id"], "x": s["x"], "y": s["y"]})
					s["sage_self_t"] = 0.0
					s["sage_self_decoding"] = false
					s["sage_self_interrupted"] = false
			else:
				s["sage_self_decoding"] = false
				s["sage_self_interrupted"] = false
		elif str(s.get("char_id", "")) == "revenant":
			if s["state"] == "downed":
				if bool(s.get("burrowed", false)):
					# 埋地計時與放血解耦：失血已在 _step_survivor 以 1.25× 推進，若已淘汰自動退出；此處僅扣埋地倒數
					s["burrow_t"] = maxf(0.0, float(s["burrow_t"]) - dt)
					if float(s["burrow_t"]) <= 0.0:
						s["burrowed"] = false
						StationRules.add_event(state, "burrow_end", str(s["name"]) + " 埋地結束回到地表", {"who": s["id"], "x": s["x"], "y": s["y"]})
				else:
					# 活屍無限倒地自癒：每次 -10%，最多疊 5 層（封頂 50% 速）
					var stacks: int = mini(int(s.get("self_revive_stacks", 0)), 5)
					var sr_mul: float = maxf(0.50, 1.0 - 0.10 * float(stacks))
					s["self_revive_prog"] = float(s.get("self_revive_prog", 0.0)) + dt * sr_mul
					if float(s["self_revive_prog"]) >= 20.0:
						s["self_revive_prog"] = 0.0
						s["self_revive_stacks"] = int(s.get("self_revive_stacks", 0)) + 1
						s["state"] = "injured"
						s["hp"] = 1.0
						s["invuln"] = 1.2
						StationRules.add_event(state, "self_revive", "%s 倒地自癒起立！（累計 %d 次）" % [str(s["name"]), int(s["self_revive_stacks"])], {"who": s["id"], "x": s["x"], "y": s["y"]})
			else:
				s["burrowed"] = false
				s["burrow_t"] = 0.0
				s["self_revive_prog"] = 0.0

	# 1) 波紋司直線波動彈道（僅穿矮垣 '='，遇高垣 '#'／巨石立即線段截停不穿牆！命中 1 人即消散無貫穿傷害！）
	var proj_arr: Array = state["projectiles"]
	var pi: int = proj_arr.size() - 1
	while pi >= 0:
		var pr: Dictionary = proj_arr[pi]
		var ox: float = float(pr["x"])
		var oy: float = float(pr["y"])
		var step_x: float = float(pr["vx"]) * dt
		var step_y: float = float(pr["vy"]) * dt
		var nx: float = ox + step_x
		var ny: float = oy + step_y
		var step_d := sqrt(step_x * step_x + step_y * step_y)
		pr["dist_left"] = float(pr["dist_left"]) - step_d
		# 逐拍線段高牆檢測（徹底杜絕薄高牆單拍跳過穿牆！）
		var blocked_high: bool = (not StationRules.in_bounds(int(floor(nx)), int(floor(ny)))) or (StationRules.trace_sight(ox, oy, nx, ny) >= StationRules.WALL_HIGH) or (StationRules.point_wall_tier(nx, ny) >= StationRules.WALL_HIGH)
		if blocked_high:
			proj_arr.remove_at(pi)
			pi -= 1
			continue
		var hit_ids: Array = pr["hit_ids"]
		var hit_r: float = float(pr.get("hit_r", 0.34)) + float(state["config"].get("radius", 0.20))
		var seg := Vector2(nx - ox, ny - oy)
		var seg_len2 := maxf(0.00001, seg.length_squared())
		var hit_someone := false
		for s in StationRules.survivor_list(state):
			if (s["state"] != "healthy" and s["state"] != "injured") or (s["id"] in hit_ids):
				continue
			var sp := Vector2(float(s["x"]) - ox, float(s["y"]) - oy)
			var t_proj := clampf(sp.dot(seg) / seg_len2, 0.0, 1.0)
			var closest := Vector2(ox, oy) + seg * t_proj
			if closest.distance_to(Vector2(float(s["x"]), float(s["y"]))) <= hit_r:
				hit_ids.append(s["id"])
				var dres: Dictionary = apply_damage(state, reg, s, 1.0, "wave_projectile", {"allow_terror_shock": false, "give_boost": true})
				if bool(dres.get("hit", false)):
					hit_someone = true
					break # 無貫穿傷害：打中 1 人立即消散停止！
		if hit_someone or float(pr["dist_left"]) <= 0.0:
			proj_arr.remove_at(pi)
			pi -= 1
			continue
		pr["x"] = nx; pr["y"] = ny
		pi -= 1

	# 2) 波紋司烈波（0.55s 落地預警博弈窗 → 持續干擾＋擊退＋二階進度回退，支援全圖自由落點與覆蓋範圍內所有封印石／傳送陣！）
	var zw_arr: Array = state["zone_waves"]
	var zi: int = zw_arr.size() - 1
	while zi >= 0:
		var zw: Dictionary = zw_arr[zi]
		if float(zw.get("telegraph", 0.0)) > 0.0:
			zw["telegraph"] = maxf(0.0, float(zw["telegraph"]) - dt)
			zi -= 1
			continue
		zw["t_left"] = float(zw["t_left"]) - dt
		if float(zw["t_left"]) <= 0.0:
			zw_arr.remove_at(zi)
			zi -= 1
			continue
		var zw_r: float = float(zw["radius"])
		# 二階質變回退進度（範圍內所有未解封封印石／已激活未開傳送陣皆受回退，已解封免疫、下限鎖 0.0）
		if bool(zw["tier2_regress"]):
			var need_m: float = float(state["config"]["machine_decode_time"])
			for m in state["machines"]:
				if not bool(m["done"]) and (str(m["id"]) == str(zw.get("target_id", "")) or StationRules._dist(float(zw["x"]), float(zw["y"]), float(m["x"]), float(m["y"])) <= zw_r + 0.6):
					m["progress"] = maxf(0.0, float(m["progress"]) - need_m * 0.010 * dt)
			if bool(state.get("gates_powered", false)):
				var need_g: float = float(state["config"]["gate_open_time"])
				for g in state["gates"]:
					if not bool(g["open"]) and (str(g["id"]) == str(zw.get("target_id", "")) or StationRules._dist(float(zw["x"]), float(zw["y"]), float(g["x"]), float(g["y"])) <= zw_r + 0.6):
						g["progress"] = maxf(0.0, float(g["progress"]) - need_g * 0.018 * dt)
		# 接觸擊退（每目標 1.5s 間隔，打斷解印／開陣）
		for s in StationRules.survivor_list(state):
			if s["state"] != "healthy" and s["state"] != "injured":
				continue
			var d := StationRules._dist(zw["x"], zw["y"], s["x"], s["y"])
			if d <= zw_r and float(s["zone_kb_cd"]) <= 0.0 and float(s.get("gale_dash_t", 0.0)) <= 0.0:
				s["zone_kb_cd"] = 1.5
				if s["action"] != null and str(s["action"]["type"]) in ["decode", "gate"]:
					s["action"] = null
				var ang := atan2(float(s["y"]) - float(zw["y"]), float(s["x"]) - float(zw["x"])) if d > 0.05 else 0.0
				var push_need: float = maxf(0.9, zw_r + 0.9 - d)
				apply_knockback_wall_safe(state, s, cos(ang), sin(ang), push_need, 0.30)
		zi -= 1

	# 3) 波紋司二階爆波（內 1.0 / 外 0.5 嚴格單圈，絕不疊加！）
	var bw_arr: Array = state["burst_waves"]
	var bwi: int = bw_arr.size() - 1
	while bwi >= 0:
		var bw: Dictionary = bw_arr[bwi]
		bw["telegraph"] = float(bw["telegraph"]) - dt
		if float(bw["telegraph"]) <= 0.0:
			var burst_hit := false
			for s in StationRules.survivor_list(state):
				if s["state"] != "healthy" and s["state"] != "injured":
					continue
				var d := StationRules._dist(bw["x"], bw["y"], s["x"], s["y"])
				if d <= float(bw["inner_r"]):
					var br1 := apply_damage(state, reg, s, 1.0, "burst_inner", {"allow_terror_shock": false, "is_aoe": true})
					if bool(br1["hit"]):
						burst_hit = true
				elif d <= float(bw["outer_r"]):
					var br2 := apply_damage(state, reg, s, 0.5, "burst_outer", {"allow_terror_shock": false, "is_aoe": true})
					if bool(br2["hit"]):
						burst_hit = true
			# 爆波技能出傷：破陣者正常觸發受擊加速，波紋司本身不吃命中擦刀後搖（僅保留極短 0.25s 施法收手）
			set_recovery(reg, 0.25)
			StationRules.add_event(state, "burst_detonate", "【爆波】引爆震盪！" + ("（命中目標）" if burst_hit else ""), {"x": bw["x"], "y": bw["y"]})
			bw_arr.remove_at(bwi)
		bwi -= 1

	# 4) 三頭犬合獵分頭倒數＋小圈自動撕咬（半徑 1.45 格，破陣者踏入即自動吃 0.5 傷並消散！）
	var hd_arr: Array = state["cerberus_heads"]
	var hi: int = hd_arr.size() - 1
	while hi >= 0:
		var hd: Dictionary = hd_arr[hi]
		var hx_h: float = float(hd["x"])
		var hy_h: float = float(hd["y"])
		var hr_h: float = float(hd.get("radius", 0.72))
		var auto_bit := false
		for s in StationRules.survivor_list(state):
			if s["state"] != "healthy" and s["state"] != "injured":
				continue
			if float(s.get("invuln", 0.0)) > 0.0 or float(s.get("gale_dash_t", 0.0)) > 0.0 or bool(s.get("on_bastion", false)):
				continue
			if StationRules._dist(hx_h, hy_h, float(s["x"]), float(s["y"])) <= hr_h and StationRules.has_attack_los(state, hx_h, hy_h, float(s["x"]), float(s["y"])):
				var d_hd := apply_damage(state, reg, s, 0.5, "cerberus_head_auto", {"allow_terror_shock": false, "give_boost": true})
				if bool(d_hd["hit"]):
					StationRules.add_event(state, "skill_head_auto_bite", "合獵卡位頭自動撕咬 %s（-0.5）後消散！" % str(s["name"]), {"who": s["id"], "x": s["x"], "y": s["y"]})
					hd_arr.remove_at(hi)
					auto_bit = true
					break
		if auto_bit:
			hi -= 1
			continue
		hd["t_left"] = float(hd["t_left"]) - dt
		if float(hd["t_left"]) <= 0.0:
			hd_arr.remove_at(hi)
		hi -= 1

	# 5) 活屍不可破壞死靈法杖（5s 必救＋零幽靈救援二次核驗！）
	var stf_arr: Array = state["necro_staffs"]
	var nsi: int = stf_arr.size() - 1
	while nsi >= 0:
		var stf: Dictionary = stf_arr[nsi]
		var target_ch: Dictionary = {}
		for c in state["chairs"]:
			if str(c["id"]) == str(stf["target_chair_id"]):
				target_ch = c
				break
		var victim := StationRules.get_player(state, str(stf["target_occupant_id"]))
		var still_valid: bool = (not target_ch.is_empty()) and str(target_ch["occupant"]) == str(stf["target_occupant_id"]) and (not victim.is_empty()) and str(victim["state"]) == "chaired"
		if not still_valid:
			# 隊友已被手動救下或尖刺已封逐 → 銷毀法杖並退冷卻（若剛插下未滿 1s 退還次數），零幽靈救援！
			var owner := StationRules.get_player(state, str(stf["owner_id"]))
			if not owner.is_empty():
				if float(stf["elapsed"]) < 1.0:
					owner["staff_charges"] = int(owner["staff_charges"]) + 1
					owner["staff_cd"] = 0.0
				else:
					owner["staff_cd"] = float(owner["staff_cd"]) * 0.5
			stf_arr.remove_at(nsi)
			nsi -= 1
			continue
		stf["elapsed"] = float(stf["elapsed"]) + dt
		stf["t_left"] = float(stf["t_left"]) - dt
		if float(stf["t_left"]) <= 0.0:
			# 倒數歸零 → 100% 必定隔空救下！
			target_ch["occupant"] = null
			victim["chair_id"] = null
			victim["state"] = "injured"
			victim["hp"] = 1.0
			victim["invuln"] = float(state["config"]["rescue_invuln"])
			victim["boost"] = 1.4
			var safe_r := find_safe_stand_pos(state, float(target_ch["x"]), float(target_ch["y"]) + 0.9, 0.30)
			victim["x"] = safe_r.x; victim["y"] = safe_r.y
			state["stats"]["rescues"] += 1
			StationRules.add_event(state, "necro_rescue", "【死靈法杖】觸發！自動隔空救下 " + str(victim["name"]) + "！", {"who": victim["id"], "x": victim["x"], "y": victim["y"]})
			stf_arr.remove_at(nsi)
		nsi -= 1

	# 6) 磐岩衛士土堡倒數（雙人同站強制 2.2× 加速崩塌；崩塌時全員走安全落點）
	var bas_arr: Array = state["bastions"]
	var sfx_arr: Array = state.get("stomp_fx", [])
	for si in range(sfx_arr.size() - 1, -1, -1):
		sfx_arr[si]["t_left"] = maxf(0.0, float(sfx_arr[si]["t_left"]) - dt)
		if float(sfx_arr[si]["t_left"]) <= 0.0:
			sfx_arr.remove_at(si)
	state["stomp_fx"] = sfx_arr
	var bsi: int = bas_arr.size() - 1
	while bsi >= 0:
		var b: Dictionary = bas_arr[bsi]
		var active_riders: Array = []
		for rid in b["riders"]:
			var rp := StationRules.get_player(state, str(rid))
			if not rp.is_empty() and (rp["state"] == "healthy" or rp["state"] == "injured") and bool(rp.get("on_bastion", false)):
				rp["x"] = b["x"]
				rp["y"] = b["y"]
				active_riders.append(rid)
		b["riders"] = active_riders
		var drain: float = 2.2 if active_riders.size() >= 2 else 1.0
		b["t_left"] = float(b["t_left"]) - dt * drain
		if active_riders.is_empty() or float(b["t_left"]) <= 0.0:
			for rid2 in active_riders:
				var rp2 := StationRules.get_player(state, str(rid2))
				if not rp2.is_empty():
					rp2["on_bastion"] = false
					var safe_b := find_safe_stand_pos(state, float(b["x"]) + 1.0, float(b["y"]), 0.30)
					rp2["x"] = safe_b.x; rp2["y"] = safe_b.y
			bas_arr.remove_at(bsi)
		bsi -= 1

# =====================================================================
# 足跡系統（心跳範圍內破陣者移動留痕；多人交疊時混雜）
# - 只有「站立狀態 healthy / injured、未埋地、未在土堡上」的破陣者，在裁決者心跳範圍內移動才落印
# - 每移動 footprint_stride（0.62 格）落一枚；單 tick 位移 > 1.0 格（瞬移／翻越／傳送）重置累積不落印
# - 混雜（mixed）：落印位置 mix_radius（1.55 格）內已有其他破陣者的足跡，或有其他破陣者本 tick 正在移動
#   → 混雜印與被交疊的舊印同時標記 mixed；分開後新落下的印自然恢復乾淨
# - 每枚存活 footprint_lifetime（5 秒），各自保存方向，場上上限 footprint_max 枚（最舊優先淘汰）
# - 對外（footprint_intel / observe_for_regulator）永不暴露 who，只給位置、方向、新鮮度、混雜標記
# =====================================================================
static func step_footprints(state: Dictionary, prev_pos: Dictionary, _dt: float) -> void:
	var cfg: Dictionary = state["config"]
	var life: float = float(cfg.get("footprint_lifetime", 5.0))
	var stride: float = maxf(0.05, float(cfg.get("footprint_stride", 0.62)))
	var mix_r: float = maxf(0.1, float(cfg.get("footprint_mix_radius", 1.55)))
	var max_fp: int = maxi(1, int(cfg.get("footprint_max", 96)))
	var hb_r: float = float(cfg.get("heartbeat_range", 11.0))
	var now_t: float = float(state["time"])
	var reg: Dictionary = StationRules.regulator_of(state)
	var rx: float = float(reg["x"])
	var ry: float = float(reg["y"])

	# 1) 移除過期足跡（保留時間先後順序：舊 → 新；小天賦【雲中漫步】縮短 2.0s）
	var kept: Array = []
	var prev_list: Array = state.get("footprints", [])
	for f in prev_list:
		var flife: float = float(f.get("life", life))
		if now_t - float(f["t"]) < flife:
			kept.append(f)

	# 2) 第一趟：篩出本 tick 有移動且符合條件的破陣者（供混雜判定用）
	var movers: Array = []
	var slist: Array = StationRules.survivor_list(state)
	for s in slist:
		var sid: String = str(s["id"])
		var st_s: String = str(s["state"])
		var eligible: bool = (st_s == "healthy" or st_s == "injured") and not bool(s.get("burrowed", false)) and not bool(s.get("on_bastion", false))
		var cur := Vector2(float(s["x"]), float(s["y"]))
		var pp: Vector2 = prev_pos.get(sid, cur)
		var mv: Vector2 = cur - pp
		var mlen: float = mv.length()
		if not eligible:
			s["fp_accum"] = 0.0
			continue
		if mlen < 0.02:
			# 原地不動（含微幅碰撞修正）：保留既有累積器，不落印
			continue
		if mlen > 1.0:
			# 瞬移／翻越／傳送：不落印且重新累積
			s["fp_accum"] = 0.0
			continue
		if StationRules._dist(rx, ry, cur.x, cur.y) > hb_r:
			s["fp_accum"] = 0.0
			continue
		movers.append({"id": sid, "cur": cur, "mv": mv, "mlen": mlen})

	# 3) 第二趟：依步幅落印
	for mo in movers:
		var sid2: String = str(mo["id"])
		var s2: Dictionary = StationRules.get_player(state, sid2)
		if s2.is_empty():
			continue
		var cur2: Vector2 = mo["cur"]
		var mlen2: float = float(mo["mlen"])
		var mv2: Vector2 = mo["mv"]
		var dir: Vector2 = mv2 / mlen2
		var accum: float = float(s2.get("fp_accum", 0.0)) + mlen2
		var seq: int = int(s2.get("fp_seq", 0))
		var emitted: int = 0
		while accum >= stride and emitted < 3:
			var back: float = accum - stride
			var px: float = cur2.x - dir.x * back
			var py: float = cur2.y - dir.y * back
			accum -= stride
			if StationRules._dist(rx, ry, px, py) > hb_r:
				continue
			seq += 1
			var mixed: bool = false
			for ef in kept:
				if str(ef.get("who", "")) != sid2 and StationRules._dist(px, py, float(ef["x"]), float(ef["y"])) <= mix_r:
					mixed = true
					ef["mixed"] = true
			for om in movers:
				if str(om["id"]) != sid2:
					var oc: Vector2 = om["cur"]
					if StationRules._dist(px, py, oc.x, oc.y) <= mix_r:
						mixed = true
			var fp_life: float = maxf(1.5, life - (2.0 if Talents.has_minor(s2, "soft_step") else 0.0))
			kept.append({"who": sid2, "x": px, "y": py, "dx": dir.x, "dy": dir.y, "t": now_t, "life": fp_life, "seq": seq, "mixed": mixed})
			emitted += 1
		s2["fp_accum"] = accum
		s2["fp_seq"] = seq

	# 4) 上限裁切（最舊的優先淘汰）
	while kept.size() > max_fp:
		kept.pop_front()
	state["footprints"] = kept
