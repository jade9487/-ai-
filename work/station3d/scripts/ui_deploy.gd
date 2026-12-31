class_name UiDeploy
extends Control
## 戰前 12 格（4×3）先後手盲選區域選點介面（對標 IVL 選點環節 UI）：
## - 三欄版面：左側裁決者頭像＋職業＋輔助特質 ｜ 中央 56×42 地圖＋4×3 選點格 ｜ 右側 4 名破陣者頭像＋大天賦圖標
## - 盲選規則：裁決者後手選點前，僅能看見破陣者選了哪 4 格（顯示 ❓ 隱藏身分），選定後雙方揭曉完整職業頭像落點！

signal deploy_confirmed(surv_cells: Array, hunter_cell: int)
signal deploy_cancelled

const Roles := preload("res://scripts/roles.gd")
const Talents := preload("res://scripts/talents.gd")

var _side := "regulator"
var _seed_val := 123456
var _phase := 0 # 0 = 破陣者先選, 1 = 裁決者盲選中, 2 = 雙方揭曉確認開局
var _surv_cells: Array = []
var _hunter_cell := -1
var _surv_roles: Array = ["revenant", "rockwall_guardian", "knight", "base_runner"]
var _hunter_role := "wave_warden"
var _hunter_trait := "blink"

var _title_lbl: Label
var _sub_lbl: Label
var _map_rect_view: TextureRect
var _cell_btns: Array = []
var _cell_icons: Array = []
var _cell_lbls: Array = []
var _left_hunter_box: VBoxContainer
var _right_surv_box: VBoxContainer
var _confirm_btn: Button
var _auto_btn: Button
var _built := false

func _ensure_built() -> void:
	if _built:
		return
	_built = true
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()

func _ready() -> void:
	_ensure_built()
	visible = false

func _build() -> void:
	var bg := ColorRect.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.015, 0.025, 0.042, 0.94)
	add_child(bg)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiKit.stylebox(Color(0.022, 0.042, 0.068, 0.97), Color(0.95, 0.78, 0.30, 0.45), 18, 2, 20, 14))
	panel.anchor_left = 0.03
	panel.anchor_right = 0.97
	panel.anchor_top = 0.03
	panel.anchor_bottom = 0.97
	add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	panel.add_child(vb)

	_title_lbl = UiKit.label("戰前區域選點｜永夜小鎮（4×3 盲選博弈）", 22, UiKit.C_AMBER, true)
	_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_title_lbl)

	_sub_lbl = UiKit.label("", 14, UiKit.C_TEXT)
	_sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sub_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(_sub_lbl)

	# 主體三欄：左裁決者 ｜ 中地圖 4×3 ｜ 右 4 破陣者
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 14)
	vb.add_child(body)

	# 左欄：裁決者卡
	var left_panel := PanelContainer.new()
	left_panel.custom_minimum_size = Vector2(215, 0)
	left_panel.add_theme_stylebox_override("panel", UiKit.stylebox(Color(0.11, 0.03, 0.05, 0.88), Color(0.95, 0.32, 0.38, 0.55), 14, 1, 14, 14))
	body.add_child(left_panel)
	_left_hunter_box = VBoxContainer.new()
	_left_hunter_box.add_theme_constant_override("separation", 10)
	_left_hunter_box.alignment = BoxContainer.ALIGNMENT_CENTER
	left_panel.add_child(_left_hunter_box)

	# 中欄：等比 56:42 地圖 + 4×3 格子按鈕
	var aspect := AspectRatioContainer.new()
	aspect.ratio = float(StationRules.W) / float(StationRules.H)
	aspect.stretch_mode = AspectRatioContainer.STRETCH_FIT
	aspect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	aspect.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(aspect)

	var map_wrap := Control.new()
	map_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	map_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	aspect.add_child(map_wrap)

	_map_rect_view = TextureRect.new()
	_map_rect_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_map_rect_view.texture = UiKit.make_map_texture()
	_map_rect_view.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_map_rect_view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_map_rect_view.stretch_mode = TextureRect.STRETCH_SCALE
	map_wrap.add_child(_map_rect_view)

	var grid := GridContainer.new()
	grid.columns = 4
	grid.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 4)
	map_wrap.add_child(grid)

	_cell_btns.clear()
	_cell_icons.clear()
	_cell_lbls.clear()
	for ci in range(12):
		var b := Button.new()
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.size_flags_vertical = Control.SIZE_EXPAND_FILL
		b.pressed.connect(_on_cell_clicked.bind(ci))
		grid.add_child(b)
		_cell_btns.append(b)

		var cv := VBoxContainer.new()
		cv.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		cv.offset_left = 4; cv.offset_right = -4; cv.offset_top = 4; cv.offset_bottom = -4
		cv.alignment = BoxContainer.ALIGNMENT_CENTER
		cv.add_theme_constant_override("separation", 4)
		cv.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(cv)

		var top_l := UiKit.label(Roles.cell_label(ci), 12, Color("e2e8f0"), true)
		top_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cv.add_child(top_l)

		var icon_wrap := CenterContainer.new()
		icon_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cv.add_child(icon_wrap)
		var icon_tr := TextureRect.new()
		icon_tr.custom_minimum_size = Vector2(46, 46)
		icon_tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon_tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon_tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon_tr.visible = false
		icon_wrap.add_child(icon_tr)
		_cell_icons.append(icon_tr)

		var bot_l := UiKit.label("", 12, Color("f8fafc"), true)
		bot_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cv.add_child(bot_l)
		_cell_lbls.append(bot_l)

	# 右欄：4 名破陣者卡
	var right_panel := PanelContainer.new()
	right_panel.custom_minimum_size = Vector2(235, 0)
	right_panel.add_theme_stylebox_override("panel", UiKit.stylebox(Color(0.025, 0.060, 0.095, 0.88), Color(0.28, 0.78, 0.95, 0.55), 14, 1, 10, 10))
	body.add_child(right_panel)
	_right_surv_box = VBoxContainer.new()
	_right_surv_box.add_theme_constant_override("separation", 8)
	_right_surv_box.alignment = BoxContainer.ALIGNMENT_CENTER
	right_panel.add_child(_right_surv_box)

	# 底部按鈕列
	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 12)
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_child(btn_row)

	var back_btn := Button.new()
	back_btn.text = "← 返回選單"
	back_btn.custom_minimum_size = Vector2(140, 42)
	UiKit.style_button(back_btn, "secondary", UiKit.C_DIM, 15)
	back_btn.pressed.connect(func(): deploy_cancelled.emit())
	btn_row.add_child(back_btn)

	_auto_btn = Button.new()
	_auto_btn.text = "🎲 一鍵合規配點"
	_auto_btn.custom_minimum_size = Vector2(170, 42)
	UiKit.style_button(_auto_btn, "secondary", UiKit.C_AMBER, 15)
	_auto_btn.pressed.connect(_on_auto_pick)
	btn_row.add_child(_auto_btn)

	_confirm_btn = Button.new()
	_confirm_btn.text = "▶ 鎖定落點並開戰"
	_confirm_btn.custom_minimum_size = Vector2(220, 42)
	UiKit.style_button(_confirm_btn, "primary", UiKit.C_CYAN, 17)
	_confirm_btn.pressed.connect(_on_confirm)
	btn_row.add_child(_confirm_btn)

func open_for(side: String, seed_val: int, hunter_role: String, surv_roles: Array, hunter_trait: String = "blink") -> void:
	_ensure_built()
	_side = side
	_seed_val = seed_val
	_hunter_role = hunter_role
	_hunter_trait = hunter_trait
	_surv_roles = surv_roles.duplicate()
	_surv_cells.clear()
	_hunter_cell = -1

	if _side == "regulator":
		# 破陣者先選 4 格，裁決者只能看到哪 4 格被佔（盲選未知身分），直到選完才雙方揭曉！
		_surv_cells = Roles.bot_pick_survivor_cells(_seed_val, -1, _surv_roles)
		_phase = 1
	else:
		# 破陣者先選自己落點格，選定後裁決者後手反選並雙方揭曉
		_surv_cells = Roles.bot_pick_survivor_cells(_seed_val, -1, _surv_roles)
		_hunter_cell = -1
		_phase = 0

	visible = true
	_refresh()

func _on_cell_clicked(ci: int) -> void:
	if _side == "regulator":
		if ci in _surv_cells:
			return
		_hunter_cell = ci
		_phase = 2
	else:
		_surv_cells = Roles.bot_pick_survivor_cells(_seed_val, ci, _surv_roles)
		_hunter_cell = Roles.bot_pick_hunter_cell(_surv_cells, _seed_val)
		_phase = 2
	_refresh()

func _on_auto_pick() -> void:
	_seed_val += 17
	_surv_cells = Roles.bot_pick_survivor_cells(_seed_val, -1, _surv_roles)
	_hunter_cell = Roles.bot_pick_hunter_cell(_surv_cells, _seed_val)
	_phase = 2
	_refresh()

func _on_confirm() -> void:
	if _surv_cells.size() < 4:
		_surv_cells = Roles.bot_pick_survivor_cells(_seed_val, -1, _surv_roles)
	if _hunter_cell < 0 or _hunter_cell in _surv_cells:
		_hunter_cell = Roles.bot_pick_hunter_cell(_surv_cells, _seed_val)
	visible = false
	deploy_confirmed.emit(_surv_cells.duplicate(), _hunter_cell)

func _rebuild_side_panels(revealed: bool) -> void:
	for ch in _left_hunter_box.get_children():
		ch.queue_free()
	for ch2 in _right_surv_box.get_children():
		ch2.queue_free()

	# 左欄：裁決者頭像 + 職業 + 輔助特質
	var h_inf: Dictionary = Roles.hunter_info(_hunter_role)
	var tr_b: Dictionary = UiKit.trait_badge_info(_hunter_trait)
	_left_hunter_box.add_child(UiKit.label("☠ 裁決者", 14, Color("fca5a5"), true))
	var hp_wrap := CenterContainer.new()
	hp_wrap.add_child(UiKit.make_portrait_box(_hunter_role, 96, Color("ff4d6d")))
	_left_hunter_box.add_child(hp_wrap)
	var hn := UiKit.label(str(h_inf["name"]), 22, UiKit.C_TEXT, true)
	hn.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_left_hunter_box.add_child(hn)
	var ht := UiKit.label(str(h_inf["tag"]), 12, Color("fda4af"))
	ht.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_left_hunter_box.add_child(ht)
	_left_hunter_box.add_child(UiKit.hsep(Color(1, 1, 1, 0.14), 1))
	var tr_p := PanelContainer.new()
	var tc: Color = tr_b["color"]
	tr_p.add_theme_stylebox_override("panel", UiKit.stylebox(Color(tc.r, tc.g, tc.b, 0.18), Color(tc.r, tc.g, tc.b, 0.75), 10, 1, 10, 8))
	var tr_v := VBoxContainer.new()
	tr_v.add_theme_constant_override("separation", 3)
	tr_p.add_child(tr_v)
	var tr_l1 := UiKit.label("%s %s" % [str(tr_b["icon"]), str(tr_b["short"])], 16, tc.lightened(0.2), true)
	tr_l1.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tr_v.add_child(tr_l1)
	var tr_l2 := UiKit.label(str(tr_b["cd_str"]), 11, UiKit.C_DIM)
	tr_l2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tr_v.add_child(tr_l2)
	_left_hunter_box.add_child(tr_p)
	var hcell_txt := ("落點：" + Roles.cell_label(_hunter_cell)) if (_hunter_cell >= 0 and (revealed or _side == "regulator")) else "落點：待後手選定"
	var hc_l := UiKit.label(hcell_txt, 13, Color("fde68a"), true)
	hc_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_left_hunter_box.add_child(hc_l)

	# 右欄：4 名破陣者頭像 + 職業 + 大天賦圖標
	_right_surv_box.add_child(UiKit.label("✦ 破陣者陣容", 14, UiKit.C_CYAN, true))
	for i in range(4):
		var cid: String = str(_surv_roles[i]) if i < _surv_roles.size() else "base_runner"
		var sinf: Dictionary = Roles.survivor_info(cid)
		var preset_id: String = Talents.default_preset_for_role(cid)
		var majors: Array = Talents.TALENT_PRESETS[preset_id]["majors"]
		var scard := PanelContainer.new()
		scard.add_theme_stylebox_override("panel", UiKit.stylebox(Color(0.04, 0.09, 0.14, 0.90), Color(0.28, 0.78, 0.95, 0.45), 10, 1, 8, 6))
		var shb := HBoxContainer.new()
		shb.add_theme_constant_override("separation", 8)
		scard.add_child(shb)
		shb.add_child(UiKit.make_portrait_box(cid, 52, UiKit.C_CYAN))
		var svb := VBoxContainer.new()
		svb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		svb.add_theme_constant_override("separation", 4)
		shb.add_child(svb)
		var cell_tag := ""
		if i < _surv_cells.size():
			if revealed or _side == "survivor":
				cell_tag = "｜" + Roles.cell_label(int(_surv_cells[i])).substr(0, 2)
			else:
				cell_tag = "｜位置盲選"
		svb.add_child(UiKit.label("S%d %s%s" % [i + 1, str(sinf["name"]), cell_tag], 13, UiKit.C_TEXT, true))
		var tal_hb := HBoxContainer.new()
		tal_hb.add_theme_constant_override("separation", 4)
		for mj in majors:
			tal_hb.add_child(UiKit.make_talent_pill(str(mj), 10))
		svb.add_child(tal_hb)
		_right_surv_box.add_child(scard)

func _refresh() -> void:
	var h_name: String = str(Roles.hunter_info(_hunter_role)["name"])
	var revealed: bool = (_phase == 2)
	if _side == "regulator":
		if not revealed:
			_sub_lbl.text = "【盲選階段】破陣者已選定 4 處區域（❓ 隱藏具體角色）→ 請點擊任一空餘格子鎖定【%s】落點，鎖定後揭曉雙方角色位置！" % h_name
		else:
			_sub_lbl.text = "【雙方已揭曉】裁決者【%s】鎖定 %s，破陣者 4 人職業落點已公開！可改選空格或點擊開戰。" % [h_name, Roles.cell_label(_hunter_cell)]
	else:
		var s1_name: String = str(Roles.survivor_info(str(_surv_roles[0]))["name"])
		if not revealed:
			_sub_lbl.text = "【先手選點】請點擊任一區域選定【S1 %s（你）】的開局位置 → 選定後裁決者後手反選並揭曉雙方位置！" % s1_name
		else:
			_sub_lbl.text = "【雙方已揭曉】我方陣型已就位，裁決者【%s】反選降落於 %s！點擊他格可重選或直接開戰。" % [h_name, Roles.cell_label(_hunter_cell)]

	_rebuild_side_panels(revealed)

	for ci in range(12):
		var b: Button = _cell_btns[ci]
		var tr: TextureRect = _cell_icons[ci]
		var bl: Label = _cell_lbls[ci]
		var s_idx: int = _surv_cells.find(ci)
		var is_h: bool = (ci == _hunter_cell)
		var bg_col := Color(0.05, 0.08, 0.12, 0.34)
		var bd_col := Color(0.85, 0.92, 1.0, 0.28)
		if s_idx >= 0:
			var r_id: String = str(_surv_roles[s_idx]) if s_idx < _surv_roles.size() else "base_runner"
			var r_nm: String = str(Roles.survivor_info(r_id)["name"])
			if _side == "regulator" and not revealed:
				# 盲選期：裁決者只知道這格有人，不知道是哪個破陣者！
				tr.texture = UiKit.char_portrait("unknown")
				tr.visible = true
				bl.text = "已選區域"
				bl.add_theme_color_override("font_color", Color("fde68a"))
			else:
				tr.texture = UiKit.char_portrait(r_id)
				tr.visible = true
				bl.text = "S%d %s%s" % [s_idx + 1, r_nm, " (你)" if (_side == "survivor" and s_idx == 0) else ""]
				bl.add_theme_color_override("font_color", Color("e0f2fe"))
			bg_col = Color(0.06, 0.42, 0.56, 0.62) if s_idx == 0 else Color(0.08, 0.30, 0.44, 0.52)
			bd_col = Color("38bdf8")
		elif is_h and revealed:
			tr.texture = UiKit.char_portrait(_hunter_role)
			tr.visible = true
			bl.text = "☠ " + h_name
			bl.add_theme_color_override("font_color", Color("fecdd3"))
			bg_col = Color(0.66, 0.12, 0.18, 0.68)
			bd_col = Color("ff4d6d")
		else:
			tr.visible = false
			bl.text = "[可選]"
			bl.add_theme_color_override("font_color", Color(0.75, 0.85, 0.92, 0.65))
		b.disabled = (_side == "regulator" and s_idx >= 0)
		b.add_theme_stylebox_override("normal", UiKit.stylebox(bg_col, bd_col, 8, 2, 4, 4))
		b.add_theme_stylebox_override("hover", UiKit.stylebox(bg_col.lightened(0.18), Color("facc15"), 8, 2, 4, 4))
		b.add_theme_stylebox_override("disabled", UiKit.stylebox(bg_col, bd_col, 8, 2, 4, 4))

	_confirm_btn.disabled = (_side == "regulator" and _hunter_cell < 0)
