class_name UiMinimap
extends Control
## 高對比戰術小地圖 v0.2.0：對應 56×42 新地圖分區與物件顏色。

var state: Dictionary = {}
var viewer := "regulator"
var human_id := "R"
var obs: Dictionary = {}
var world: World = null
var _t := 0.0
var _bg_tex: ImageTexture = null
var _bg_map_key := ""
var _map_size := Vector2i(StationRules.W, StationRules.H)

func _ensure_bg_tex() -> void:
	var map: Dictionary = state.get("match_map", {})
	var dims := Vector2i(int(map.get("width", StationRules.W)), int(map.get("height", StationRules.H)))
	var key := "%s:%dx%d" % [str(map.get("id", "legacy")), dims.x, dims.y]
	if _bg_tex != null and _bg_map_key == key:
		return
	_map_size = dims
	var rows: Array
	if map.is_empty():
		StationRules.ensure_map()
		rows = StationRules.MAP_ROWS
	else:
		rows = map["rows"]
	var img := Image.create(dims.x, dims.y, false, Image.FORMAT_RGBA8)
	for ty in range(dims.y):
		var row: String = rows[ty]
		for tx in range(dims.x):
			var c: String = row[tx]
			var col: Color
			if c == "#":
				col = Color("7b4636")
			elif c == "=":
				col = Color("d8c39b")
			elif c == "o":
				col = Color("64748b")
			elif c == "W":
				col = Color("38bdf8")
			elif not map.is_empty():
				col = Color("4b5b52")
			else:
				var rk: String = StationRules.region_of(tx, ty)
				var fc: Color = StationRules.REGION_COLORS.get(rk, Color("8fa888"))
				col = fc.darkened(0.32)
			img.set_pixel(tx, ty, col)
	_bg_tex = ImageTexture.create_from_image(img)
	_bg_map_key = key

func _ready() -> void:
	custom_minimum_size = Vector2(320, 244)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func bind(w: World) -> void:
	world = w

func update_data(st: Dictionary, viewer_side: String, hid: String, ob: Dictionary) -> void:
	state = st
	viewer = viewer_side
	human_id = hid
	obs = ob
	_ensure_bg_tex()

func _process(delta: float) -> void:
	_t += delta
	if is_visible_in_tree():
		queue_redraw()

func _map_rect() -> Rect2:
	var sz := size
	var cell: float = minf((sz.x - 10.0) / float(_map_size.x), (sz.y - 10.0) / float(_map_size.y))
	var w := cell * float(_map_size.x)
	var h := cell * float(_map_size.y)
	return Rect2((sz.x - w) * 0.5, (sz.y - h) * 0.5, w, h)

func _m(mx: float, my: float, r: Rect2) -> Vector2:
	return Vector2(r.position.x + mx / float(_map_size.x) * r.size.x, r.position.y + my / float(_map_size.y) * r.size.y)

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.06, 0.08, 0.11, 0.90), true)
	_ensure_bg_tex()
	var r := _map_rect()
	var cw := r.size.x / float(_map_size.x)
	var ch := r.size.y / float(_map_size.y)
	# 用 1 次快取貼圖繪製整張 56×42 靜態地圖（取代原本每幀 2,352 次 draw_rect）
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	draw_texture_rect(_bg_tex, r, false)

	draw_rect(r.grow(1.0), Color(0.9, 0.95, 1.0, 0.45), false, 1.0)
	if state.is_empty():
		return

	# 木板（區分安全板／博弈板／危險板色調）
	for pal in state["pallets"]:
		var p := _m(float(pal["x"]), float(pal["y"]), r)
		var stp: String = str(pal["state"])
		var tier: String = str(pal.get("tier", "mindgame"))
		var col_up := Color("fb923c") if tier == "safe" else (Color("ef4444") if tier == "unsafe" else Color("f59e0b"))
		if stp == "upright":
			draw_rect(Rect2(p - Vector2(cw * 0.45, ch * 0.45), Vector2(cw * 0.9, ch * 0.9)), col_up, true)
		elif stp == "dropped":
			draw_rect(Rect2(p - Vector2(cw * 0.55, ch * 0.55), Vector2(cw * 1.1, ch * 1.1)), Color("fde047"), true)

	# 拘束椅
	for c in state["chairs"]:
		var cp := _m(float(c["x"]), float(c["y"]), r)
		var occ: bool = c["occupant"] != null
		draw_circle(cp, maxf(cw * 0.65, 2.8), Color("ff3b30") if occ else Color("991b1b"))
		if occ:
			draw_arc(cp, cw * (1.2 + 0.5 * sin(_t * 6.0)), 0.0, TAU, 16, Color(1, 0.3, 0.3, 0.85), 1.4)

	# 機台
	for m in state["machines"]:
		var mp := _m(float(m["x"]), float(m["y"]), r)
		var mc := Color("22c55e") if bool(m["done"]) else Color("38bdf8").lerp(Color("facc15"), clampf(float(m["progress"]) / maxf(float(state["config"]["machine_decode_time"]), 1.0), 0.0, 1.0))
		draw_rect(Rect2(mp - Vector2(cw * 0.7, ch * 0.7), Vector2(cw * 1.4, ch * 1.4)), mc, true)
		if float(m["ping"]) > 0.0:
			draw_arc(mp, cw * 2.2, 0.0, TAU, 16, mc, 1.5)

	# 逃生門
	for g in state["gates"]:
		var gp := _m(float(g["x"]), float(g["y"]), r)
		var gc := Color("10b981") if bool(g["open"]) else (Color("f59e0b") if bool(state["gates_powered"]) else Color("c026d3"))
		draw_rect(Rect2(gp - Vector2(cw * 0.9, ch * 0.9), Vector2(cw * 1.8, ch * 1.8)), gc, true)

	# 監管者宏觀層：正在修的機台抖動脈衝（不顯示精準百分比）
	if viewer == "regulator":
		var macro: Dictionary = obs.get("macro", {})
		for am in macro.get("active_machines", []):
			var amp := _m(float(am["x"]), float(am["y"]), r)
			draw_arc(amp, cw * (1.4 + 0.45 * sin(_t * 7.0)), 0.0, TAU, 16, Color(0.98, 0.78, 0.25, 0.85), 1.5)
		# 高牆遮蔽區的最後已知殘影
		for lk in obs.get("last_known", []):
			var lkp := _m(float(lk["x"]), float(lk["y"]), r)
			draw_arc(lkp, maxf(cw * 0.85, 3.2), 0.0, TAU, 12, Color(0.82, 0.86, 0.92, 0.55), 1.2)
		# 低牆穿透區：只畫輪廓環與移動向量，不畫完整實體點
		for sil in obs.get("silhouettes", []):
			var sp := _m(float(sil["x"]), float(sil["y"]), r)
			draw_arc(sp, maxf(cw * 0.9, 3.6), 0.0, TAU, 16, Color("38bdf8"), 1.6)
			var vx := float(sil.get("vx", 0.0))
			var vy := float(sil.get("vy", 0.0))
			if sqrt(vx * vx + vy * vy) > 0.35:
				var vn := Vector2(vx, vy).normalized()
				draw_line(sp, sp + vn * maxf(cw * 1.6, 7.0), Color("7dd3fc"), 1.4)
		# 裁決者專屬：心跳範圍內破陣者移動留下的足跡（青=單人／琥珀=2人以上交疊，越新越亮越大）
		for fp in obs.get("footprints", []):
			var fpp := _m(float(fp["x"]), float(fp["y"]), r)
			var fresh: float = clampf(float(fp.get("fresh", 0.0)), 0.0, 1.0)
			var f_mix: bool = bool(fp.get("mixed", false))
			var base_c: Color = Color("ffb020") if f_mix else Color("3fe8ff")
			var fa: float = 0.22 + 0.72 * fresh
			draw_circle(fpp, maxf(cw * (0.30 + 0.22 * fresh), 1.3), Color(base_c.r, base_c.g, base_c.b, fa))
			if fresh >= 0.35:
				var fdir := Vector2(float(fp.get("dir_x", 0.0)), float(fp.get("dir_y", 0.0)))
				draw_line(fpp, fpp + fdir * maxf(cw * (0.7 + 0.6 * fresh), 3.0), Color(base_c.r, base_c.g, base_c.b, minf(1.0, fa + 0.15)), 1.2)

	# 角色（嚴格依視角層顯示）
	for p in state["players"]:
		var st_p: String = str(p["state"])
		if st_p == "escaped" or st_p == "eliminated":
			continue
		var pos := _m(float(p["x"]), float(p["y"]), r)
		if p["id"] == "R":
			if viewer == "regulator" or bool(obs.get("regulator", {}).get("visible", false)):
				draw_circle(pos, maxf(cw * 0.95, 4.0), Color("ff4d6d"))
				draw_arc(pos, maxf(cw * 1.1, 4.6), 0.0, TAU, 16, Color.WHITE, 1.2)
		else:
			var show_s: bool = (viewer == "survivor") or (str(p["id"]) == human_id)
			if not show_s and viewer == "regulator":
				for v in obs.get("visible", []):
					if str(v["id"]) == str(p["id"]):
						show_s = true
						break
			if show_s:
				var scol := Color("22d3ee") if p["id"] == human_id else (Color("fde047") if st_p == "injured" else (Color("fb7185") if st_p in ["downed", "chaired"] else Color("4ade80")))
				draw_circle(pos, maxf(cw * 0.78, 3.2), scol)

	# 求生者心跳模糊方向弧（隔牆時不畫精準紅點，只畫 8 方位粗方向弧）
	if viewer == "survivor":
		var rinfo: Dictionary = obs.get("regulator", {})
		if str(rinfo.get("tier", "none")) == "heartbeat":
			var me_p := StationRules.get_player(state, human_id)
			if not me_p.is_empty():
				var mp2 := _m(float(me_p["x"]), float(me_p["y"]), r)
				var ang := atan2(float(rinfo.get("dir_y", 0.0)), float(rinfo.get("dir_x", 1.0)))
				draw_arc(mp2, maxf(cw * 2.4, 11.0), ang - 0.55, ang + 0.55, 12, Color(1.0, 0.30, 0.42, 0.9), 2.4)
