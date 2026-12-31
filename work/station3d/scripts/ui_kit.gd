class_name UiKit
extends RefCounted
## 共用 UI 素材：字型（Windows 系統字型，含繁體中文）、顏色、樣式與小工具。

const C_BG := Color("071018")
const C_PANEL := Color(0.027, 0.063, 0.090, 0.88)
const C_PANEL_SOLID := Color("0a1722")
const C_LINE := Color(0.45, 0.86, 0.92, 0.22)
const C_TEXT := Color("e9f4f6")
const C_DIM := Color("93b3bd")
const C_FAINT := Color("66838d")
const C_CYAN := Color("5fe0e6")
const C_MINT := Color("63e6a8")
const C_AMBER := Color("ffc857")
const C_RED := Color("ff5c7a")
const C_VIOLET := Color("b596ff")
const C_PINK := Color("ff9ad5")
const C_ORANGE := Color("ff8a4c")
const C_INK := Color("04141a")

const ID_COLORS := {
	"R": Color("ff5c7a"),
	"S1": Color("5fe0e6"),
	"S2": Color("7ee787"),
	"S3": Color("ffc857"),
	"S4": Color("ff9ad5")
}
const STATION_COLORS := {
	"A": Color("4fd1ff"),
	"B": Color("ff8a4c"),
	"C": Color("7ef0a8"),
	"U1": Color("ffd166"),
	"U2": Color("7aa8ff")
}

static var font_regular: SystemFont
static var font_bold: SystemFont

static func _static_init() -> void:
	font_regular = _make_font(500)
	font_bold = _make_font(700)

static func _make_font(weight: int) -> SystemFont:
	var f := SystemFont.new()
	f.font_names = PackedStringArray([
		"Microsoft JhengHei UI", "Microsoft JhengHei", "PingFang TC", "Heiti TC",
		"Noto Sans CJK TC", "Noto Sans TC", "Arial Unicode MS", "sans-serif"
	])
	f.font_weight = weight
	f.allow_system_fallback = true
	f.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	f.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO
	return f

static func make_theme() -> Theme:
	var th := Theme.new()
	th.default_font = font_regular
	th.default_font_size = 18
	th.set_color("font_color", "Label", C_TEXT)
	return th

static func side_color(id) -> Color:
	return ID_COLORS.get(str(id), C_CYAN)

static func hex(c: Color) -> String:
	return "#" + c.to_html(false)

static func fmt_time(sec: float) -> String:
	var s := int(max(0.0, floor(sec)))
	return "%d:%02d" % [int(s / 60), s % 60]

static func fmt_clock(sec: float) -> String:
	return "%.1f" % sec

static func stylebox(bg: Color, border: Color, radius: int = 12, border_w: int = 1, pad_h: float = 14.0, pad_v: float = 10.0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad_h
	sb.content_margin_right = pad_h
	sb.content_margin_top = pad_v
	sb.content_margin_bottom = pad_v
	sb.anti_aliasing = true
	return sb

static func panel_style(bg: Color = C_PANEL, border: Color = C_LINE, radius: int = 14, pad_h: float = 16.0, pad_v: float = 12.0) -> StyleBoxFlat:
	return stylebox(bg, border, radius, 1, pad_h, pad_v)

static func make_panel(bg: Color = C_PANEL, border: Color = C_LINE, radius: int = 14, pad_h: float = 16.0, pad_v: float = 12.0) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", panel_style(bg, border, radius, pad_h, pad_v))
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p

static func label(text: String, size: int = 18, color: Color = C_TEXT, bold: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if bold:
		l.add_theme_font_override("font", font_bold)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

static func rich(size: int = 16, color: Color = C_TEXT, min_h: float = 0.0) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.scroll_active = false
	r.fit_content = min_h <= 0.0
	r.selection_enabled = false
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.add_theme_font_override("normal_font", font_regular)
	r.add_theme_font_override("bold_font", font_bold)
	r.add_theme_font_size_override("normal_font_size", size)
	r.add_theme_font_size_override("bold_font_size", size)
	r.add_theme_color_override("default_color", color)
	if min_h > 0.0:
		r.custom_minimum_size.y = min_h
	return r

static func _btn_colors(b: Button, normal: Color, hover: Color, pressed: Color, font: Color, border: Color, hover_border: Color, font_size: int, bold: bool = true) -> void:
	b.add_theme_font_override("font", font_bold if bold else font_regular)
	b.add_theme_font_size_override("font_size", font_size)
	b.add_theme_color_override("font_color", font)
	b.add_theme_color_override("font_hover_color", font)
	b.add_theme_color_override("font_pressed_color", font)
	b.add_theme_color_override("font_focus_color", font)
	b.add_theme_color_override("font_disabled_color", Color(font.r, font.g, font.b, 0.35))
	b.add_theme_stylebox_override("normal", stylebox(normal, border, 12, 1, 18, 12))
	b.add_theme_stylebox_override("hover", stylebox(hover, hover_border, 12, 1, 18, 12))
	b.add_theme_stylebox_override("pressed", stylebox(pressed, hover_border, 12, 2, 18, 12))
	b.add_theme_stylebox_override("disabled", stylebox(Color(normal.r, normal.g, normal.b, 0.5), Color(border.r, border.g, border.b, 0.4), 12, 1, 18, 12))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())

static func style_button(b: Button, kind: String = "secondary", accent: Color = C_CYAN, font_size: int = 20) -> void:
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	match kind:
		"primary":
			_btn_colors(b, accent.darkened(0.12), accent.lightened(0.18), accent.darkened(0.28), C_INK, accent.lightened(0.1), accent.lightened(0.4), font_size, true)
		"gold":
			_btn_colors(b, Color("f2b544"), Color("ffd36a"), Color("d99a2e"), C_INK, Color("ffe3a0"), Color("fff1cc"), font_size, true)
		"ghost":
			_btn_colors(b, Color(1, 1, 1, 0.03), Color(1, 1, 1, 0.10), Color(1, 1, 1, 0.16), C_DIM, Color(1, 1, 1, 0.10), Color(accent.r, accent.g, accent.b, 0.65), font_size, false)
		"tab":
			_btn_colors(b, Color(1, 1, 1, 0.04), Color(1, 1, 1, 0.10), Color(1, 1, 1, 0.14), C_DIM, Color(1, 1, 1, 0.12), Color(accent.r, accent.g, accent.b, 0.5), font_size, true)
		"tab_on":
			_btn_colors(b, Color(accent.r, accent.g, accent.b, 0.22), Color(accent.r, accent.g, accent.b, 0.30), Color(accent.r, accent.g, accent.b, 0.34), C_TEXT, Color(accent.r, accent.g, accent.b, 0.85), accent.lightened(0.3), font_size, true)
		"card":
			_btn_colors(b, Color(0.04, 0.09, 0.13, 0.82), Color(0.06, 0.13, 0.18, 0.92), Color(0.05, 0.11, 0.15, 0.96), C_TEXT, Color(1, 1, 1, 0.14), Color(accent.r, accent.g, accent.b, 0.6), font_size, true)
		"card_on":
			_btn_colors(b, Color(accent.r, accent.g, accent.b, 0.16), Color(accent.r, accent.g, accent.b, 0.22), Color(accent.r, accent.g, accent.b, 0.26), C_TEXT, accent, accent.lightened(0.35), font_size, true)
		"danger":
			_btn_colors(b, Color(C_RED.r, C_RED.g, C_RED.b, 0.16), Color(C_RED.r, C_RED.g, C_RED.b, 0.26), Color(C_RED.r, C_RED.g, C_RED.b, 0.32), C_TEXT, Color(C_RED.r, C_RED.g, C_RED.b, 0.7), C_RED, font_size, true)
		_:
			_btn_colors(b, Color(1, 1, 1, 0.06), Color(1, 1, 1, 0.12), Color(1, 1, 1, 0.16), C_TEXT, Color(1, 1, 1, 0.18), Color(accent.r, accent.g, accent.b, 0.75), font_size, true)

static func caps_label(text: String, color: Color = C_DIM, size: int = 14) -> Label:
	var l := label(text, size, color, true)
	return l

static func hsep(color: Color = Color(1, 1, 1, 0.08), h: float = 1.0) -> ColorRect:
	var c := ColorRect.new()
	c.color = color
	c.custom_minimum_size = Vector2(0, h)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c

static func spacer(w: float = 0.0, h: float = 0.0, expand: bool = false) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(w, h)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if expand:
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return c

static func make_bar(fill: Color, bg: Color = Color(1, 1, 1, 0.08), h: float = 8.0) -> ProgressBar:
	var pb := ProgressBar.new()
	pb.show_percentage = false
	pb.min_value = 0.0
	pb.max_value = 1.0
	pb.value = 0.0
	pb.custom_minimum_size = Vector2(0, h)
	pb.add_theme_stylebox_override("background", stylebox(bg, Color(0, 0, 0, 0), int(h), 0, 0, 0))
	pb.add_theme_stylebox_override("fill", stylebox(fill, Color(0, 0, 0, 0), int(h), 0, 0, 0))
	pb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return pb

# =====================================================================
# 角色樣貌頭像繪製（對應實機 3D 外觀）、天賦/特質徽章、地圖底圖快取
# =====================================================================
static var _portrait_cache: Dictionary = {}
static var _map_tex_cache: ImageTexture = null

static func talent_badge_info(tid: String) -> Dictionary:
	match tid:
		"last_spark":
			return {"icon": "♥", "short": "復燃", "color": Color("fb7185")}
		"oath_guard":
			return {"icon": "🛡", "short": "誓約", "color": Color("f59e0b")}
		"wind_vault":
			return {"icon": "⚡", "short": "疾跨", "color": Color("38bdf8")}
		"phase_step":
			return {"icon": "🌀", "short": "殘影", "color": Color("a78bfa")}
		_:
			return {"icon": "✦", "short": tid, "color": C_CYAN}

static func trait_badge_info(tid: String) -> Dictionary:
	match tid:
		"teleport":
			return {"icon": "🌀", "short": "虛空傳送", "cd_str": "開場50s / CD100s", "color": Color("c084fc")}
		_:
			return {"icon": "⚡", "short": "瞬閃", "cd_str": "開場60s / CD120s", "color": Color("facc15")}

static func make_talent_pill(tid: String, font_sz: int = 12, active_txt: String = "") -> PanelContainer:
	var info := talent_badge_info(tid)
	var col: Color = info["color"]
	var p := PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_theme_stylebox_override("panel", stylebox(Color(col.r, col.g, col.b, 0.22), Color(col.r, col.g, col.b, 0.78), 7, 1, 7, 2))
	var txt := "%s %s" % [str(info["icon"]), str(info["short"])]
	if active_txt != "":
		txt += " " + active_txt
	p.add_child(label(txt, font_sz, col.lightened(0.25), true))
	return p

static func make_map_texture() -> ImageTexture:
	if _map_tex_cache != null:
		return _map_tex_cache
	StationRules.ensure_map()
	var img := Image.create(StationRules.W, StationRules.H, false, Image.FORMAT_RGBA8)
	for ty in range(StationRules.H):
		var row: String = StationRules.MAP_ROWS[ty]
		for tx in range(StationRules.W):
			var c: String = row[tx]
			var col: Color
			if c == "#":
				col = Color("2e2524")
			elif c == "=":
				col = Color("c99c5e")
			elif c == "o":
				col = Color("567a94")
			elif c == "P":
				col = Color("f59e0b")
			elif c == "W":
				col = Color("38bdf8")
			elif c == "M":
				col = Color("2563eb")
			elif c == "C":
				col = Color("dc2626")
			elif c == "B":
				col = Color("ec4899")
			elif c == "G":
				col = Color("a855f7")
			else:
				var rk: String = StationRules.region_of(tx, ty)
				col = StationRules.REGION_COLORS.get(rk, Color("8fa888")).darkened(0.28)
			img.set_pixel(tx, ty, col)
	_map_tex_cache = ImageTexture.create_from_image(img)
	return _map_tex_cache

static func _px_rect(img: Image, x0: int, y0: int, w: int, h: int, col: Color) -> void:
	var iw := img.get_width()
	var ih := img.get_height()
	for y in range(maxi(0, y0), mini(ih, y0 + h)):
		for x in range(maxi(0, x0), mini(iw, x0 + w)):
			img.set_pixel(x, y, col)

static func _px_circle(img: Image, cx: float, cy: float, r: float, col: Color) -> void:
	var iw := img.get_width()
	var ih := img.get_height()
	var r2 := r * r
	for y in range(maxi(0, int(floor(cy - r))), mini(ih, int(ceil(cy + r)) + 1)):
		for x in range(maxi(0, int(floor(cx - r))), mini(iw, int(ceil(cx + r)) + 1)):
			var dx := float(x) - cx
			var dy := float(y) - cy
			if dx * dx + dy * dy <= r2:
				img.set_pixel(x, y, col)

static func _px_ring(img: Image, cx: float, cy: float, r_in: float, r_out: float, col: Color) -> void:
	var iw := img.get_width()
	var ih := img.get_height()
	var ri2 := r_in * r_in
	var ro2 := r_out * r_out
	for y in range(maxi(0, int(floor(cy - r_out))), mini(ih, int(ceil(cy + r_out)) + 1)):
		for x in range(maxi(0, int(floor(cx - r_out))), mini(iw, int(ceil(cx + r_out)) + 1)):
			var d2 := (float(x) - cx) * (float(x) - cx) + (float(y) - cy) * (float(y) - cy)
			if d2 >= ri2 and d2 <= ro2:
				img.set_pixel(x, y, col)

static func _px_tri(img: Image, x0: float, y0: float, x1: float, y1: float, x2: float, y2: float, col: Color) -> void:
	var min_x := maxi(0, int(floor(minf(x0, minf(x1, x2)))))
	var max_x := mini(img.get_width() - 1, int(ceil(maxf(x0, maxf(x1, x2)))))
	var min_y := maxi(0, int(floor(minf(y0, minf(y1, y2)))))
	var max_y := mini(img.get_height() - 1, int(ceil(maxf(y0, maxf(y1, y2)))))
	var denom := (y1 - y2) * (x0 - x2) + (x2 - x1) * (y0 - y2)
	if absf(denom) < 1e-5:
		return
	for y in range(min_y, max_y + 1):
		for x in range(min_x, max_x + 1):
			var a := ((y1 - y2) * (float(x) - x2) + (x2 - x1) * (float(y) - y2)) / denom
			var b := ((y2 - y0) * (float(x) - x2) + (x0 - x2) * (float(y) - y2)) / denom
			var c := 1.0 - a - b
			if a >= 0.0 and b >= 0.0 and c >= 0.0:
				img.set_pixel(x, y, col)

static func char_portrait(char_id: String, banned: bool = false) -> ImageTexture:
	var key := char_id + ("_ban" if banned else "")
	if _portrait_cache.has(key):
		return _portrait_cache[key]
	var sz := 64
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	# 背景漸層
	var bg_top := Color("121e2e")
	var bg_bot := Color("070c14")
	match char_id:
		"wave_warden":
			bg_top = Color("0c233a"); bg_bot = Color("06101c")
		"cerberus":
			bg_top = Color("340c16"); bg_bot = Color("12050a")
		"revenant":
			bg_top = Color("0b2a26"); bg_bot = Color("051212")
		"rockwall_guardian":
			bg_top = Color("302214"); bg_bot = Color("140e08")
		"knight":
			bg_top = Color("222938"); bg_bot = Color("0e121a")
		"gale_feather":
			bg_top = Color("0c2b3b"); bg_bot = Color("06141e")
		"sage":
			bg_top = Color("25163a"); bg_bot = Color("0f081a")
		"ascetic":
			bg_top = Color("362410"); bg_bot = Color("160e06")
		"unknown":
			bg_top = Color("142430"); bg_bot = Color("09121a")
		_:
			bg_top = Color("162634"); bg_bot = Color("0a121a")
	for y in range(sz):
		var t := float(y) / float(sz - 1)
		var c := bg_top.lerp(bg_bot, t)
		for x in range(sz):
			img.set_pixel(x, y, c)

	# 依各角色實際外觀繪製高辨識度半身頭像
	match char_id:
		"wave_warden":
			# 背後發光氣功環 + 青藍斗篷 + 寬檐竹笠 + 右側白青長劍
			_px_ring(img, 32, 30, 17, 21, Color("38bdf8"))
			_px_ring(img, 32, 30, 19, 20, Color("e0f2fe"))
			_px_tri(img, 14, 62, 50, 62, 32, 34, Color("1e3a5f"))
			_px_circle(img, 32, 33, 8.5, Color("1e293b"))
			_px_tri(img, 8, 28, 56, 28, 32, 12, Color("2b4c72"))
			_px_rect(img, 12, 27, 40, 3, Color("d4af37"))
			_px_rect(img, 26, 33, 4, 2, Color("67e8f9"))
			_px_rect(img, 34, 33, 4, 2, Color("67e8f9"))
			_px_rect(img, 52, 10, 3, 44, Color("e0f2fe"))
		"cerberus":
			# 三顆黑曜石冥犬頭 + 緋紅肩甲與三對紅眼
			_px_rect(img, 12, 42, 40, 22, Color("241529"))
			_px_rect(img, 14, 40, 36, 5, Color("fb7185"))
			# 左頭 / 右頭 / 中央主頭
			for hx in [16, 48, 32]:
				var hy := 24 if hx == 32 else 30
				var hr := 10.0 if hx == 32 else 8.0
				_px_circle(img, float(hx), float(hy), hr, Color("1c1224"))
				_px_tri(img, float(hx) - hr * 0.9, float(hy) - 3, float(hx) - hr * 0.2, float(hy) - 4, float(hx) - hr * 0.7, float(hy) - hr - 5, Color("2e1d3b"))
				_px_tri(img, float(hx) + hr * 0.9, float(hy) - 3, float(hx) + hr * 0.2, float(hy) - 4, float(hx) + hr * 0.7, float(hy) - hr - 5, Color("2e1d3b"))
				_px_rect(img, hx - 4, hy - 1, 3, 2, Color("ff3b5c"))
				_px_rect(img, hx + 2, hy - 1, 3, 2, Color("ff3b5c"))
		"revenant":
			# 破舊暗綠兜帽 + 蒼綠鬼眼 + 死靈法杖
			_px_tri(img, 12, 62, 50, 62, 31, 34, Color("143632"))
			_px_tri(img, 15, 38, 47, 38, 31, 10, Color("1d4a44"))
			_px_circle(img, 31, 29, 9.5, Color("0a1716"))
			_px_circle(img, 27, 29, 2.2, Color("4ade80"))
			_px_circle(img, 35, 29, 2.2, Color("4ade80"))
			_px_rect(img, 50, 14, 3, 46, Color("8b7355"))
			_px_circle(img, 51.5, 14, 5.5, Color("2dd4bf"))
			_px_circle(img, 51.5, 14, 2.5, Color("ccfbf1"))
		"rockwall_guardian":
			# 厚重岩甲肩盾 + 雙角岩盔 + 琥珀護目
			_px_rect(img, 10, 42, 44, 22, Color("5c4a38"))
			_px_rect(img, 18, 20, 28, 24, Color("78644f"))
			_px_tri(img, 18, 24, 24, 20, 10, 9, Color("d97706"))
			_px_tri(img, 46, 24, 40, 20, 54, 9, Color("d97706"))
			_px_rect(img, 22, 29, 20, 4, Color("fbbf24"))
			_px_rect(img, 28, 46, 8, 12, Color("f59e0b"))
		"knight":
			# 銀金尖頂戰盔 + T字面甲 + 金邊鳶盾
			_px_tri(img, 12, 62, 52, 62, 32, 36, Color("334155"))
			_px_circle(img, 32, 28, 12, Color("cbd5e1"))
			_px_tri(img, 24, 18, 40, 18, 32, 6, Color("fbbf24"))
			_px_rect(img, 23, 26, 18, 3, Color("0f172a"))
			_px_rect(img, 30, 26, 4, 12, Color("0f172a"))
			_px_rect(img, 25, 27, 4, 2, Color("38bdf8"))
			_px_rect(img, 35, 27, 4, 2, Color("38bdf8"))
			_px_tri(img, 44, 38, 58, 38, 51, 58, Color("eab308"))
		"gale_feather":
			# 雙翼青羽 + 疾風兜帽 + 亮青眼眸
			_px_tri(img, 4, 22, 22, 32, 10, 46, Color("38bdf8"))
			_px_tri(img, 60, 22, 42, 32, 54, 46, Color("38bdf8"))
			_px_tri(img, 16, 62, 48, 62, 32, 34, Color("0e4b66"))
			_px_circle(img, 32, 27, 10.5, Color("155e75"))
			_px_circle(img, 32, 28, 7.5, Color("e2e8f0"))
			_px_rect(img, 27, 27, 3, 2, Color("0284c7"))
			_px_rect(img, 34, 27, 3, 2, Color("0284c7"))
		"sage":
			# 紫金尖頂法師帽 + 懸浮秘術卡牌
			_px_tri(img, 14, 62, 50, 62, 32, 34, Color("3b1f66"))
			_px_circle(img, 32, 31, 8.5, Color("e2e8f0"))
			_px_rect(img, 12, 24, 40, 4, Color("eab308"))
			_px_tri(img, 18, 24, 46, 24, 34, 5, Color("6d28d9"))
			_px_rect(img, 27, 30, 3, 2, Color("7c3aed"))
			_px_rect(img, 34, 30, 3, 2, Color("7c3aed"))
			_px_rect(img, 47, 34, 11, 15, Color("c4b5fd"))
			_px_rect(img, 49, 36, 7, 11, Color("6d28d9"))
		"ascetic":
			# 金光佛環 + 苦行僧侶 + 頸間琥珀念珠
			_px_ring(img, 32, 26, 15, 18, Color("f59e0b"))
			_px_tri(img, 14, 62, 50, 62, 32, 34, Color("78350f"))
			_px_circle(img, 32, 27, 9.5, Color("f3d5b5"))
			_px_rect(img, 27, 27, 3, 2, Color("451a03"))
			_px_rect(img, 34, 27, 3, 2, Color("451a03"))
			for bx in [22, 27, 32, 37, 42]:
				_px_circle(img, float(bx), 41.0 + absf(float(bx) - 32.0) * 0.25, 2.5, Color("fbbf24"))
		"unknown":
			# 盲選隱藏身分：問號剪影
			_px_circle(img, 32, 26, 13, Color("1e3a4c"))
			_px_tri(img, 14, 62, 50, 62, 32, 36, Color("162c3a"))
			_px_ring(img, 32, 23, 5, 8.5, Color("fbbf24"))
			_px_rect(img, 22, 24, 10, 10, Color("1e3a4c"))
			_px_rect(img, 30, 29, 4, 8, Color("fbbf24"))
			_px_circle(img, 32, 42, 2.5, Color("fbbf24"))
		_:
			# 基礎破陣者：青藍探險兜帽
			_px_tri(img, 14, 62, 50, 62, 32, 34, Color("1e3a5f"))
			_px_circle(img, 32, 26, 10.5, Color("38bdf8"))
			_px_circle(img, 32, 27, 7.5, Color("e2e8f0"))
			_px_rect(img, 27, 26, 3, 2, Color("0f172a"))
			_px_rect(img, 34, 26, 3, 2, Color("0f172a"))

	# 若為禁用狀態：暗化 + 紅色斜槓禁標 ⊘
	if banned:
		for y in range(sz):
			for x in range(sz):
				var oc := img.get_pixel(x, y)
				var g := oc.r * 0.3 + oc.g * 0.59 + oc.b * 0.11
				img.set_pixel(x, y, Color(g * 0.55, g * 0.42, g * 0.42, 1.0))
		_px_ring(img, 32, 32, 20, 25, Color("ef4444"))
		for d in range(-18, 19):
			for w in range(-2, 3):
				var px := 32 + d + w
				var py := 32 + d
				if px >= 0 and px < sz and py >= 0 and py < sz:
					img.set_pixel(px, py, Color("ef4444"))

	var tex := ImageTexture.create_from_image(img)
	_portrait_cache[key] = tex
	return tex

static func make_portrait_box(char_id: String, px_size: int = 56, border_col: Color = C_CYAN, banned: bool = false) -> PanelContainer:
	var p := PanelContainer.new()
	p.custom_minimum_size = Vector2(px_size, px_size)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_theme_stylebox_override("panel", stylebox(Color(0.03, 0.05, 0.08, 0.95), border_col, 8, 2, 2, 2))
	var tr := TextureRect.new()
	tr.texture = char_portrait(char_id, banned)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	tr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tr.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(tr)
	return p

# =====================================================================
# 圓形剪影狀態圖標（對標第五人格健康/受傷/倒地/拘束/淘汰圓形剪影徽章）
# =====================================================================
static var _status_icon_cache: Dictionary = {}

static func _px_line(img: Image, x0: float, y0: float, x1: float, y1: float, thick: float, col: Color) -> void:
	var steps := maxi(1, int(ceil(Vector2(x1 - x0, y1 - y0).length() * 1.5)))
	for i in range(steps + 1):
		var t := float(i) / float(steps)
		_px_circle(img, lerpf(x0, x1, t), lerpf(y0, y1, t), thick, col)

static func status_medallion(st_s: String, hp_val: float = 2.0, chair_ratio: float = 0.0, oath_active: bool = false, burrowed: bool = false, on_bastion: bool = false) -> ImageTexture:
	# 量化 key 以高速快取（不每幀重繪）
	var q_hp := int(round(clampf(hp_val, 0.0, 2.0) * 2.0))
	var q_ch := int(round(clampf(chair_ratio, 0.0, 1.0) * 10.0)) if st_s == "chaired" else 0
	var key := "%s_%d_%d_%d_%d_%d" % [st_s, q_hp, q_ch, 1 if oath_active else 0, 1 if burrowed else 0, 1 if on_bastion else 0]
	if _status_icon_cache.has(key):
		return _status_icon_cache[key]

	var sz := 64
	var cx := 31.5
	var cy := 31.5
	var rad := 28.5
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))

	# 1) 決定圓底色、液面填充高度與填充色、外環色
	var bg_c := Color(0.14, 0.17, 0.22, 0.90)
	var fill_c := Color(0.0, 0.0, 0.0, 0.0)
	var fill_h := 0.0 # 0..1 從底部往上填
	var rim_c := Color(0.55, 0.62, 0.72, 0.85)
	var sil_c := Color(0.95, 0.97, 1.0, 0.96)

	if st_s == "eliminated":
		bg_c = Color(0.12, 0.13, 0.15, 0.55)
		rim_c = Color(0.32, 0.35, 0.40, 0.45)
		sil_c = Color(0.52, 0.55, 0.60, 0.52)
	elif st_s == "escaped":
		bg_c = Color(0.05, 0.22, 0.19, 0.92)
		fill_c = Color(0.10, 0.65, 0.48, 0.88)
		fill_h = 0.45
		rim_c = Color("34d399")
		sil_c = Color("ecfdf5")
	elif st_s == "chaired":
		bg_c = Color(0.18, 0.10, 0.08, 0.94)
		fill_c = Color(0.78, 0.28, 0.10, 0.92) if chair_ratio < 0.5 else Color(0.86, 0.16, 0.18, 0.94)
		fill_h = maxf(0.48, clampf(chair_ratio, 0.0, 1.0))
		rim_c = Color("ff4d6d") if chair_ratio >= 0.5 else Color("f97316")
		sil_c = Color("fff7ed")
	elif st_s == "carried":
		bg_c = Color(0.20, 0.09, 0.18, 0.94)
		fill_c = Color(0.68, 0.18, 0.42, 0.88)
		fill_h = 0.55
		rim_c = Color("f472b6")
		sil_c = Color("fdf2f8")
	elif st_s == "downed":
		bg_c = Color(0.18, 0.12, 0.09, 0.94)
		fill_c = Color(0.76, 0.32, 0.12, 0.90)
		fill_h = 0.54
		rim_c = Color("fb923c")
		sil_c = Color("fff7ed")
	elif burrowed:
		bg_c = Color(0.07, 0.18, 0.18, 0.94)
		fill_c = Color(0.12, 0.46, 0.42, 0.90)
		fill_h = 0.52
		rim_c = Color("2dd4bf")
		sil_c = Color("ccfbf1")
	elif on_bastion:
		bg_c = Color(0.18, 0.14, 0.09, 0.94)
		fill_c = Color(0.58, 0.42, 0.22, 0.90)
		fill_h = 0.38
		rim_c = Color("f59e0b")
		sil_c = Color("fef3c7")
	elif st_s == "injured":
		# 明確區分 3 檔受傷血量：1.5血(吃0.5傷=淺黃1/4)、1.0血(吃1.0傷=琥珀1/2)、0.5血(吃1.5傷=危急橙紅3/4)！
		if q_hp >= 3:
			bg_c = Color(0.14, 0.17, 0.19, 0.92)
			fill_c = Color(0.84, 0.72, 0.22, 0.88)
			fill_h = 0.28
			rim_c = Color("fef08a")
			sil_c = Color("fefce8")
		elif q_hp == 2:
			bg_c = Color(0.17, 0.16, 0.14, 0.92)
			fill_c = Color(0.82, 0.54, 0.12, 0.90)
			fill_h = 0.52
			rim_c = Color("facc15")
			sil_c = Color("fefce8")
		else:
			bg_c = Color(0.20, 0.11, 0.10, 0.94)
			fill_c = Color(0.86, 0.24, 0.14, 0.94)
			fill_h = 0.78
			rim_c = Color("ff4d6d")
			sil_c = Color("fff1f2")
	else:
		# healthy
		bg_c = Color(0.11, 0.16, 0.22, 0.90)
		rim_c = Color(0.45, 0.72, 0.85, 0.78)
		sil_c = Color("f1f5f9")

	if oath_active:
		rim_c = Color("fbbf24")

	# 畫圓形基底、液面高度與光暈邊框
	var y_cut := cy + rad - (2.0 * rad * fill_h)
	for y in range(sz):
		for x in range(sz):
			var dx := float(x) - cx
			var dy := float(y) - cy
			var d := sqrt(dx * dx + dy * dy)
			if d > rad + 1.5:
				continue
			if d >= rad - 1.8:
				var a := clampf(1.0 - maxf(0.0, d - rad) / 1.5, 0.0, 1.0)
				img.set_pixel(x, y, Color(rim_c.r, rim_c.g, rim_c.b, rim_c.a * a))
			else:
				var col := fill_c if (fill_h > 0.01 and float(y) >= y_cut) else bg_c
				# 微暗角增加立體圓徽章質感
				var vig := 1.0 - clampf((d / rad) * (d / rad) * 0.28, 0.0, 0.28)
				img.set_pixel(x, y, Color(col.r * vig, col.g * vig, col.b * vig, col.a))

	# 2) 畫對應姿態的人形剪影（拘束改為「封界尖刺」雙尖刺＋緋紅禁環＋過半光帶！）
	if st_s == "chaired":
		# 封界尖刺底座與左右雙黑曜尖刺
		_px_rect(img, 17, 46, 30, 5, Color("18141e"))
		_px_tri(img, 15, 47, 23, 47, 19, 10, Color("120e18")) # 左尖刺
		_px_tri(img, 41, 47, 49, 47, 45, 10, Color("120e18")) # 右尖刺
		# 尖刺緋紅符文邊光
		_px_line(img, 19, 12, 17, 46, 1.0, Color("ff4d6d"))
		_px_line(img, 45, 12, 47, 46, 1.0, Color("ff4d6d"))
		# 中央受拘束者人形剪影
		_px_circle(img, 32, 22, 4.5, sil_c)
		_px_rect(img, 27, 27, 10, 17, sil_c)
		# 上下兩道緋紅禁錮光環
		_px_line(img, 18, 28, 46, 28, 1.6, Color("ff3b5c"))
		_px_line(img, 18, 40, 46, 40, 1.6, Color("ff3b5c"))
		# 中央橙亮過半封線橫光帶
		for x in range(6, 58):
			var dx_c := float(x) - cx
			if dx_c * dx_c <= (rad - 2.0) * (rad - 2.0):
				img.set_pixel(x, 33, Color("fdba74"))
				img.set_pixel(x, 34, Color("fb923c"))
	elif st_s == "downed":
		# 倒地：跪地抱頭彎曲人形剪影
		_px_circle(img, 25, 22, 4.8, sil_c)
		_px_line(img, 26, 27, 34, 38, 3.6, sil_c) # 彎曲軀幹
		_px_line(img, 34, 38, 25, 48, 3.0, sil_c) # 跪膝大腿
		_px_line(img, 25, 48, 39, 49, 2.6, sil_c) # 小腿貼地
		_px_line(img, 29, 30, 21, 18, 2.1, sil_c) # 雙手護頭
	elif st_s == "carried":
		# 攝縛：雙腳懸空被提起的剪影
		_px_circle(img, 32, 17, 4.6, sil_c)
		_px_line(img, 32, 22, 32, 36, 3.4, sil_c)
		_px_line(img, 32, 26, 23, 35, 2.2, sil_c)
		_px_line(img, 32, 26, 41, 35, 2.2, sil_c)
		_px_line(img, 32, 36, 27, 49, 2.4, sil_c)
		_px_line(img, 32, 36, 37, 49, 2.4, sil_c)
		_px_line(img, 22, 29, 42, 29, 1.6, Color("ff4d6d"))
	elif st_s == "injured":
		# 受傷：微前傾跛行奔跑剪影
		_px_circle(img, 28, 17, 4.6, sil_c)
		_px_line(img, 29, 22, 33, 36, 3.5, sil_c)
		_px_line(img, 30, 25, 22, 34, 2.2, sil_c) # 捂傷手臂
		_px_line(img, 31, 25, 39, 33, 2.2, sil_c)
		_px_line(img, 33, 36, 26, 50, 2.5, sil_c)
		_px_line(img, 33, 36, 41, 49, 2.5, sil_c)
	elif st_s == "escaped":
		# 撤離：衝出傳送門剪影
		_px_circle(img, 36, 17, 4.5, sil_c)
		_px_line(img, 35, 22, 30, 35, 3.3, sil_c)
		_px_line(img, 33, 25, 44, 29, 2.2, sil_c)
		_px_line(img, 33, 25, 22, 31, 2.2, sil_c)
		_px_line(img, 30, 35, 41, 48, 2.4, sil_c)
		_px_line(img, 30, 35, 20, 46, 2.4, sil_c)
	elif burrowed:
		# 埋地：地面土堆＋露出兜帽上半身
		_px_circle(img, 32, 25, 5.2, sil_c)
		_px_tri(img, 18, 48, 46, 48, 32, 30, sil_c)
		_px_line(img, 14, 48, 50, 48, 2.2, Color("2dd4bf"))
	elif on_bastion:
		# 土堡高台：站在石柱上的人形
		_px_rect(img, 20, 40, 24, 14, Color("d97706"))
		_px_circle(img, 32, 16, 4.3, sil_c)
		_px_line(img, 32, 21, 32, 33, 3.0, sil_c)
		_px_line(img, 32, 33, 28, 40, 2.2, sil_c)
		_px_line(img, 32, 33, 36, 40, 2.2, sil_c)
	else:
		# healthy 或 eliminated：正立人形剪影
		_px_circle(img, 32, 17, 5.0, sil_c)
		_px_line(img, 32, 23, 32, 38, 4.0, sil_c)
		_px_line(img, 32, 25, 23, 36, 2.4, sil_c)
		_px_line(img, 32, 25, 41, 36, 2.4, sil_c)
		_px_line(img, 32, 38, 27, 51, 2.6, sil_c)
		_px_line(img, 32, 38, 37, 51, 2.6, sil_c)

	if oath_active:
		_px_ring(img, cx, cy, rad - 2.2, rad + 0.5, Color("fbbf24"))

	var tex := ImageTexture.create_from_image(img)
	_status_icon_cache[key] = tex
	return tex
