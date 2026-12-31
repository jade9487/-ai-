class_name UiReplay
extends Control
## 3D 導播回放劇院（對標賽事級 BP / 12 格選點 / 回放廣播 HUD）
## - Step 1：左右分屏 BO1 BP（破陣者禁選＋4 人頭像與大天賦 ｜ 裁決者禁選＋監管頭像與單一輔助特質）
## - Step 2：三欄 4×3 區域選點地圖（左監管 ｜ 中地圖疊 4×3 職業頭像 ｜ 右 4 求生）
## - Step 3：純淨導播回放 HUD（上中極簡條 ｜ 左可折疊 7 台封印石進度 ｜ 右 4+1 點擊切視角＋道具 CD 欄 ｜ 日誌預設隱藏）

signal back_to_menu
signal replay_loaded(state: Dictionary)

const Roles := preload("res://scripts/roles.gd")
const Talents := preload("res://scripts/talents.gd")

const MINOR_ZH := {
	"self_rise": "絕處逢生",
	"slow_chair": "假寐",
	"quick_heal": "癒合/醫者",
	"heavy_slam": "巨力",
	"soft_step": "雲中漫步",
	"iron_will": "不屈不撓",
	"beacon_link": "受難"
}

const STATE_ZH := {
	"healthy": "健康",
	"injured": "受傷",
	"downed": "倒地",
	"carried": "攝縛",
	"chaired": "拘束",
	"escaped": "撤離",
	"eliminated": "封逐"
}

var _picker_overlay: Control
var _list_box: VBoxContainer
var _picker_count_lbl: Label
var _ctrl_bar: PanelContainer
var _ctrl_restore_btn: Button
var _ctrl_hidden: bool = false
var _event_panel: PanelContainer
var _event_label: Label
var _minimap_panel: PanelContainer
var _minimap: UiMinimap
var _title_lbl: Label
var _time_lbl: Label
var _slider: HSlider
var _play_btn: Button
var _map_btn: Button
var _log_btn: Button
var _pov_btn: Button
var _deploy_btn: Button

# 廣播 HUD 元件（Step 3）
var _broadcast_hud: Control
var _top_pill_lbl: Label
var _left_mach_panel: PanelContainer
var _mach_rows_box: VBoxContainer
var _mach_collapse_btn: Button
var _mach_collapsed: bool = false
var _mach_rows: Array = [] # [{name, bar, pct, row}]
var _right_pov_panel: PanelContainer
var _pov_cards_box: VBoxContainer
var _pov_cards: Dictionary = {} # actor_id -> {panel, state_lbl, skill_lbl, bar, talent_lbl}

# 賽前兩段式導播介面（Step 1 BP / Step 2 選點）
var _intro_overlay: Control
var _intro_stage: int = 0 # 0=關閉(正播放), 1=BP 陣容與天賦, 2=4×3 區域選點圖
var _intro_step1_box: HBoxContainer
var _intro_step2_box: VBoxContainer
var _intro_bp_left: VBoxContainer
var _intro_bp_right: VBoxContainer
var _intro_deploy_left: VBoxContainer
var _intro_deploy_right: VBoxContainer
var _intro_grid: GridContainer
var _intro_deploy_note: Label
var _intro_next_btn: Button
var _intro_prev_btn: Button
var _intro_title_lbl: Label
var _spd_btns: Dictionary = {}
var _cam_btns: Dictionary = {}
var _true_pov_fog: bool = true

var _replays: Array = []
var _cur_data: Dictionary = {}
var _cur_state: Dictionary = {}
var _frames: Array = []
var _events: Array = []
var _ev_cursor: int = 0
var _last_ev_t: float = -1.0
var _last_atk_seq: int = 0
var _pending_atk_fx: bool = false
var _pending_fx_events: Array = []
var _duration: float = 0.0
var _play_t: float = 0.0
var _playing: bool = false
var _standby_t: float = 0.0
var _speed: float = 1.0
var _cam_target: String = "overview"
var _show_minimap: bool = false
var _show_log: bool = false
var _dragging_slider: bool = false
var _built: bool = false

func _ensure_built() -> void:
	if _built:
		return
	_built = true
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_picker()
	_build_broadcast_hud()
	_build_controls()

func _ready() -> void:
	_ensure_built()
	visible = false

func _build_picker() -> void:
	_picker_overlay = Control.new()
	_picker_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_picker_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_picker_overlay)

	var bg := ColorRect.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.015, 0.030, 0.050, 0.90)
	_picker_overlay.add_child(bg)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiKit.stylebox(Color(0.022, 0.048, 0.076, 0.96), Color(0.95, 0.78, 0.30, 0.45), 18, 2, 26, 20))
	panel.anchor_left = 0.10; panel.anchor_right = 0.90
	panel.anchor_top = 0.06; panel.anchor_bottom = 0.94
	_picker_overlay.add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	panel.add_child(vb)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	vb.add_child(head)
	var title_vb := VBoxContainer.new()
	title_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_vb.add_theme_constant_override("separation", 2)
	head.add_child(title_vb)
	title_vb.add_child(UiKit.label("🎬 封界競技 3D 導播回放劇院", 28, UiKit.C_AMBER, true))
	_picker_count_lbl = UiKit.label("點擊任一場次即可 3D 全景／跟拍重播（⭐ 標記為系統精選高燃名局）", 14, UiKit.C_DIM)
	title_vb.add_child(_picker_count_lbl)

	var ref_btn := Button.new()
	ref_btn.text = "↻ 重新掃描"
	ref_btn.custom_minimum_size = Vector2(120, 42)
	UiKit.style_button(ref_btn, "secondary", UiKit.C_CYAN, 15)
	ref_btn.pressed.connect(refresh_list)
	head.add_child(ref_btn)

	var back_btn := Button.new()
	back_btn.text = "← 返回主選單"
	back_btn.custom_minimum_size = Vector2(140, 42)
	UiKit.style_button(back_btn, "ghost", UiKit.C_RED, 15)
	back_btn.pressed.connect(func(): back_to_menu.emit())
	head.add_child(back_btn)

	vb.add_child(UiKit.hsep(Color(1, 1, 1, 0.10), 1))

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vb.add_child(scroll)

	_list_box = VBoxContainer.new()
	_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_box.add_theme_constant_override("separation", 10)
	scroll.add_child(_list_box)

func _build_broadcast_hud() -> void:
	_broadcast_hud = Control.new()
	_broadcast_hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_broadcast_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_broadcast_hud.visible = false
	add_child(_broadcast_hud)

	# 1) 上中極簡戰況條
	var top_pill := PanelContainer.new()
	top_pill.anchor_left = 0.5; top_pill.anchor_right = 0.5
	top_pill.offset_left = -250; top_pill.offset_right = 250
	top_pill.offset_top = 10; top_pill.offset_bottom = 48
	top_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_pill.add_theme_stylebox_override("panel", UiKit.stylebox(Color(0.02, 0.04, 0.07, 0.80), Color(0.95, 0.78, 0.30, 0.45), 14, 1, 16, 6))
	_broadcast_hud.add_child(top_pill)
	_top_pill_lbl = UiKit.label("剩餘 5 座封印石 ｜ 裂隙未開啟 ｜ 撤離 0・封逐 0", 15, Color("fef3c7"), true)
	_top_pill_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	top_pill.add_child(_top_pill_lbl)

	# 2) 左側可折疊「7 台封印石進度」欄
	_left_mach_panel = PanelContainer.new()
	_left_mach_panel.anchor_left = 0.0; _left_mach_panel.anchor_right = 0.0
	_left_mach_panel.offset_left = 14; _left_mach_panel.offset_right = 236
	_left_mach_panel.offset_top = 62; _left_mach_panel.offset_bottom = 62
	_left_mach_panel.grow_vertical = Control.GROW_DIRECTION_END
	_left_mach_panel.add_theme_stylebox_override("panel", UiKit.stylebox(Color(0.02, 0.04, 0.07, 0.80), Color(0.45, 0.86, 0.92, 0.32), 12, 1, 10, 8))
	_broadcast_hud.add_child(_left_mach_panel)

	var lvb := VBoxContainer.new()
	lvb.add_theme_constant_override("separation", 6)
	_left_mach_panel.add_child(lvb)

	var lhead := HBoxContainer.new()
	lhead.add_theme_constant_override("separation", 6)
	lvb.add_child(lhead)
	var ltitle := UiKit.label("⚙ 封印石進度 (7)", 13, UiKit.C_AMBER, true)
	ltitle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lhead.add_child(ltitle)
	_mach_collapse_btn = Button.new()
	_mach_collapse_btn.text = "◀"
	_mach_collapse_btn.custom_minimum_size = Vector2(28, 24)
	UiKit.style_button(_mach_collapse_btn, "ghost", UiKit.C_CYAN, 11)
	_mach_collapse_btn.pressed.connect(_toggle_mach_panel)
	lhead.add_child(_mach_collapse_btn)

	_mach_rows_box = VBoxContainer.new()
	_mach_rows_box.add_theme_constant_override("separation", 5)
	lvb.add_child(_mach_rows_box)

	_mach_rows.clear()
	for mi in range(7):
		var rbox := HBoxContainer.new()
		rbox.add_theme_constant_override("separation", 6)
		rbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_mach_rows_box.add_child(rbox)

		var ml := UiKit.label("◆ M%d" % (mi + 1), 12, UiKit.C_TEXT, true)
		ml.custom_minimum_size = Vector2(44, 0)
		rbox.add_child(ml)

		var pb := UiKit.make_bar(Color("f59e0b"), Color(1, 1, 1, 0.10), 10.0)
		pb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		rbox.add_child(pb)

		var pl := UiKit.label("0%", 11, UiKit.C_DIM, true)
		pl.custom_minimum_size = Vector2(36, 0)
		pl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		rbox.add_child(pl)

		_mach_rows.append({"name": ml, "bar": pb, "pct": pl, "row": rbox})

	# 3) 右側可點擊 4 破陣者 + 1 裁決者視角切換與道具 CD 欄
	_right_pov_panel = PanelContainer.new()
	_right_pov_panel.anchor_left = 1.0; _right_pov_panel.anchor_right = 1.0
	_right_pov_panel.offset_left = -318; _right_pov_panel.offset_right = -14
	_right_pov_panel.offset_top = 56; _right_pov_panel.offset_bottom = 56
	_right_pov_panel.grow_vertical = Control.GROW_DIRECTION_END
	_right_pov_panel.add_theme_stylebox_override("panel", UiKit.stylebox(Color(0.02, 0.04, 0.07, 0.78), Color(0.95, 0.78, 0.30, 0.30), 12, 1, 8, 8))
	_broadcast_hud.add_child(_right_pov_panel)

	_pov_cards_box = VBoxContainer.new()
	_pov_cards_box.add_theme_constant_override("separation", 6)
	_right_pov_panel.add_child(_pov_cards_box)

	# 4) 獨立可開關小地圖（預設關閉，不干擾畫面）
	_minimap_panel = PanelContainer.new()
	_minimap_panel.anchor_left = 0.0; _minimap_panel.anchor_right = 0.0
	_minimap_panel.anchor_top = 1.0; _minimap_panel.anchor_bottom = 1.0
	_minimap_panel.offset_left = 16; _minimap_panel.offset_right = 274
	_minimap_panel.offset_top = -322; _minimap_panel.offset_bottom = -124
	_minimap_panel.add_theme_stylebox_override("panel", UiKit.stylebox(Color(0.02, 0.04, 0.07, 0.88), Color(0.45, 0.86, 0.92, 0.35), 12, 1, 6, 6))
	_minimap_panel.visible = false
	_broadcast_hud.add_child(_minimap_panel)
	_minimap = UiMinimap.new()
	_minimap.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_minimap_panel.add_child(_minimap)

func _toggle_mach_panel() -> void:
	_mach_collapsed = not _mach_collapsed
	_mach_rows_box.visible = not _mach_collapsed
	_mach_collapse_btn.text = "▶" if _mach_collapsed else "◀"
	_left_mach_panel.offset_right = 152 if _mach_collapsed else 236

func _rebuild_pov_cards() -> void:
	if _pov_cards_box == null or _cur_state.is_empty():
		return
	for ch in _pov_cards_box.get_children():
		ch.queue_free()
	_pov_cards.clear()

	var hdr := UiKit.label("🎥 點擊角色卡切換視角（再點回全景）", 11, UiKit.C_DIM, true)
	hdr.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pov_cards_box.add_child(hdr)

	var order := ["S1", "S2", "S3", "S4", "R"]
	for aid in order:
		var p := StationRules.get_player(_cur_state, aid)
		if p.is_empty():
			continue
		var is_h: bool = (aid == "R")
		var cid: String = str(p.get("char_id", "wave_warden" if is_h else "base_runner"))
		var rname: String = str(Roles.hunter_info(cid)["name"]) if is_h else str(Roles.survivor_info(cid)["name"])

		var card := PanelContainer.new()
		card.mouse_filter = Control.MOUSE_FILTER_STOP
		card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		card.gui_input.connect(_on_pov_card_input.bind(aid))
		_pov_cards_box.add_child(card)

		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 8)
		hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(hb)

		hb.add_child(UiKit.make_portrait_box(cid, 48 if is_h else 44, Color("ff4d6d") if is_h else UiKit.C_CYAN))

		var vb := VBoxContainer.new()
		vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		vb.add_theme_constant_override("separation", 2)
		vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hb.add_child(vb)

		var row_top := HBoxContainer.new()
		row_top.add_theme_constant_override("separation", 6)
		row_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vb.add_child(row_top)

		var title_s := ("☠ " + rname) if is_h else ("%s %s" % [aid, rname])
		var nm_l := UiKit.label(title_s, 13, Color("fecdd3") if is_h else UiKit.C_TEXT, true)
		nm_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row_top.add_child(nm_l)

		var st_icon := TextureRect.new()
		st_icon.custom_minimum_size = Vector2(30, 30)
		st_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		st_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		st_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		st_icon.visible = not is_h
		row_top.add_child(st_icon)

		var st_l := UiKit.label("", 12, UiKit.C_MINT, true)
		row_top.add_child(st_l)

		var bar := UiKit.make_bar(Color("ff4d6d") if is_h else Color("f59e0b"), Color(1, 1, 1, 0.12), 6.0)
		bar.visible = is_h
		vb.add_child(bar)

		var sk_l := UiKit.label("", 11, Color("fde68a"), true)
		vb.add_child(sk_l)

		var tl_l := UiKit.label("", 10, UiKit.C_DIM)
		vb.add_child(tl_l)

		_pov_cards[aid] = {
			"panel": card,
			"state_icon": st_icon,
			"state_lbl": st_l,
			"skill_lbl": sk_l,
			"talent_lbl": tl_l,
			"bar": bar,
			"is_h": is_h,
			"cid": cid
		}

func _on_pov_card_input(event: InputEvent, aid: String) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		select_portrait(aid)

func _build_controls() -> void:
	# 左下實時戰況事件流（預設隱藏！由「📜 日誌」按鈕切換）
	_event_panel = PanelContainer.new()
	_event_panel.anchor_left = 0.0; _event_panel.anchor_right = 0.0
	_event_panel.anchor_top = 1.0; _event_panel.anchor_bottom = 1.0
	_event_panel.offset_left = 16; _event_panel.offset_right = 460
	_event_panel.offset_top = -270; _event_panel.offset_bottom = -124
	_event_panel.add_theme_stylebox_override("panel", UiKit.stylebox(Color(0.02, 0.04, 0.07, 0.82), Color(0.45, 0.86, 0.92, 0.28), 12, 1, 12, 8))
	_event_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_event_panel.visible = false
	add_child(_event_panel)

	var ev_vb := VBoxContainer.new()
	ev_vb.add_theme_constant_override("separation", 4)
	ev_vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_event_panel.add_child(ev_vb)
	ev_vb.add_child(UiKit.label("導播戰況實況日誌", 13, UiKit.C_AMBER, true))
	_event_label = UiKit.label("", 12, UiKit.C_TEXT)
	_event_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ev_vb.add_child(_event_label)

	# 底部播放控制條
	_ctrl_bar = PanelContainer.new()
	_ctrl_bar.anchor_left = 0.0; _ctrl_bar.anchor_right = 1.0
	_ctrl_bar.anchor_top = 1.0; _ctrl_bar.anchor_bottom = 1.0
	_ctrl_bar.offset_left = 16; _ctrl_bar.offset_right = -16
	_ctrl_bar.offset_top = -114; _ctrl_bar.offset_bottom = -12
	_ctrl_bar.add_theme_stylebox_override("panel", UiKit.stylebox(Color(0.018, 0.038, 0.062, 0.92), Color(0.95, 0.78, 0.30, 0.42), 14, 1, 16, 10))
	_ctrl_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	_ctrl_bar.visible = false
	add_child(_ctrl_bar)

	var cv := VBoxContainer.new()
	cv.add_theme_constant_override("separation", 8)
	_ctrl_bar.add_child(cv)

	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override("separation", 12)
	cv.add_child(row1)
	_title_lbl = UiKit.label("回放載入中", 14, UiKit.C_AMBER, true)
	_title_lbl.custom_minimum_size = Vector2(260, 0)
	row1.add_child(_title_lbl)

	_slider = HSlider.new()
	_slider.min_value = 0.0
	_slider.max_value = 100.0
	_slider.step = 0.25
	_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_slider.drag_started.connect(func(): _dragging_slider = true)
	_slider.drag_ended.connect(func(_changed: bool):
		_dragging_slider = false
		_play_t = clampf(float(_slider.value), 0.0, _duration)
	)
	_slider.value_changed.connect(func(v: float):
		if _dragging_slider:
			_play_t = clampf(v, 0.0, _duration)
	)
	row1.add_child(_slider)

	_time_lbl = UiKit.label("00:00 / 00:00", 14, UiKit.C_CYAN, true)
	_time_lbl.custom_minimum_size = Vector2(130, 0)
	_time_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row1.add_child(_time_lbl)

	var hide_bar_btn := Button.new()
	hide_bar_btn.text = "▼ 隱藏 [H]"
	hide_bar_btn.custom_minimum_size = Vector2(88, 28)
	UiKit.style_button(hide_bar_btn, "ghost", UiKit.C_DIM, 11)
	hide_bar_btn.pressed.connect(toggle_ctrl_bar)
	row1.add_child(hide_bar_btn)

	# 底部控制列收起後的極小展開鈕（不擋畫面，也可按 H 鍵開關）
	_ctrl_restore_btn = Button.new()
	_ctrl_restore_btn.text = "▲ 展開控制列 [H]"
	_ctrl_restore_btn.anchor_left = 0.5; _ctrl_restore_btn.anchor_right = 0.5
	_ctrl_restore_btn.anchor_top = 1.0; _ctrl_restore_btn.anchor_bottom = 1.0
	_ctrl_restore_btn.offset_left = -74; _ctrl_restore_btn.offset_right = 74
	_ctrl_restore_btn.offset_top = -34; _ctrl_restore_btn.offset_bottom = -8
	UiKit.style_button(_ctrl_restore_btn, "ghost", UiKit.C_AMBER, 11)
	_ctrl_restore_btn.modulate = Color(1, 1, 1, 0.72)
	_ctrl_restore_btn.visible = false
	_ctrl_restore_btn.pressed.connect(toggle_ctrl_bar)
	add_child(_ctrl_restore_btn)

	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 6)
	cv.add_child(row2)

	var b_rew := Button.new()
	b_rew.text = "⏮ -10s"
	b_rew.custom_minimum_size = Vector2(70, 34)
	UiKit.style_button(b_rew, "secondary", UiKit.C_CYAN, 12)
	b_rew.pressed.connect(func(): seek_rel(-10.0))
	row2.add_child(b_rew)

	_play_btn = Button.new()
	_play_btn.text = "⏸ 暫停"
	_play_btn.custom_minimum_size = Vector2(82, 34)
	UiKit.style_button(_play_btn, "primary", UiKit.C_CYAN, 13)
	_play_btn.pressed.connect(toggle_play)
	row2.add_child(_play_btn)

	var b_fwd := Button.new()
	b_fwd.text = "⏭ +10s"
	b_fwd.custom_minimum_size = Vector2(70, 34)
	UiKit.style_button(b_fwd, "secondary", UiKit.C_CYAN, 12)
	b_fwd.pressed.connect(func(): seek_rel(10.0))
	row2.add_child(b_fwd)

	row2.add_child(UiKit.spacer(6, 0))
	for sp_v in [0.5, 1.0, 2.0, 4.0]:
		var sb := Button.new()
		sb.text = "%.1f×" % sp_v if sp_v < 1.0 else "%d×" % int(sp_v)
		sb.custom_minimum_size = Vector2(44, 34)
		sb.pressed.connect(_set_speed.bind(sp_v))
		row2.add_child(sb)
		_spd_btns[sp_v] = sb

	row2.add_child(UiKit.spacer(8, 0))
	for cm in [["overview", "🎥全景"], ["R", "☠裁決"], ["S1", "S1"], ["S2", "S2"], ["S3", "S3"], ["S4", "S4"]]:
		var cb := Button.new()
		cb.text = str(cm[1])
		cb.custom_minimum_size = Vector2(60 if str(cm[0]).length() > 2 else 38, 34)
		cb.pressed.connect(_set_cam.bind(str(cm[0])))
		row2.add_child(cb)
		_cam_btns[str(cm[0])] = cb

	row2.add_child(UiKit.spacer(6, 0, true))

	_log_btn = Button.new()
	_log_btn.text = "📜 日誌:關"
	_log_btn.custom_minimum_size = Vector2(88, 34)
	_log_btn.pressed.connect(toggle_log)
	row2.add_child(_log_btn)

	_map_btn = Button.new()
	_map_btn.text = "🗺 小地圖:關"
	_map_btn.custom_minimum_size = Vector2(94, 34)
	_map_btn.pressed.connect(toggle_minimap)
	row2.add_child(_map_btn)

	_pov_btn = Button.new()
	_pov_btn.text = "👁 真實視野"
	_pov_btn.custom_minimum_size = Vector2(92, 34)
	_pov_btn.pressed.connect(toggle_true_pov)
	row2.add_child(_pov_btn)

	_deploy_btn = Button.new()
	_deploy_btn.text = "⊞ BP/選點"
	_deploy_btn.custom_minimum_size = Vector2(88, 34)
	_deploy_btn.pressed.connect(func(): _open_intro_stage(1))
	row2.add_child(_deploy_btn)

	var list_btn := Button.new()
	list_btn.text = "📋 換一場"
	list_btn.custom_minimum_size = Vector2(82, 34)
	UiKit.style_button(list_btn, "gold", UiKit.C_AMBER, 12)
	list_btn.pressed.connect(show_picker)
	row2.add_child(list_btn)

	var exit_btn := Button.new()
	exit_btn.text = "← 主選單"
	exit_btn.custom_minimum_size = Vector2(82, 34)
	UiKit.style_button(exit_btn, "ghost", UiKit.C_RED, 12)
	exit_btn.pressed.connect(func(): back_to_menu.emit())
	row2.add_child(exit_btn)

	# ── 賽前導播兩段式全螢幕介面：Step 1 BP 分屏 → Step 2 三欄 4×3 地圖選點 ──
	_intro_overlay = Control.new()
	_intro_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_intro_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_intro_overlay.visible = false
	add_child(_intro_overlay)
	var ibg := ColorRect.new()
	ibg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ibg.color = Color(0.012, 0.020, 0.038, 0.96)
	_intro_overlay.add_child(ibg)

	var ipanel := PanelContainer.new()
	ipanel.add_theme_stylebox_override("panel", UiKit.stylebox(Color(0.020, 0.038, 0.064, 0.98), Color(0.95, 0.78, 0.30, 0.50), 18, 2, 22, 16))
	ipanel.anchor_left = 0.03; ipanel.anchor_right = 0.97
	ipanel.anchor_top = 0.03; ipanel.anchor_bottom = 0.97
	_intro_overlay.add_child(ipanel)

	var ivb := VBoxContainer.new()
	ivb.add_theme_constant_override("separation", 12)
	ipanel.add_child(ivb)

	_intro_title_lbl = UiKit.label("賽前 BP｜禁選、出戰角色頭像與天賦配置", 24, UiKit.C_AMBER, true)
	_intro_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ivb.add_child(_intro_title_lbl)
	ivb.add_child(UiKit.hsep(Color(1, 1, 1, 0.12), 1))

	# Step 1：左右分屏 BP（左破陣者 62% ｜ 右裁決者 38%）
	_intro_step1_box = HBoxContainer.new()
	_intro_step1_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_intro_step1_box.add_theme_constant_override("separation", 16)
	ivb.add_child(_intro_step1_box)

	var bp_left_p := PanelContainer.new()
	bp_left_p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bp_left_p.size_flags_stretch_ratio = 1.55
	bp_left_p.add_theme_stylebox_override("panel", UiKit.stylebox(Color(0.022, 0.052, 0.088, 0.90), Color(0.28, 0.78, 0.95, 0.45), 14, 1, 14, 12))
	_intro_step1_box.add_child(bp_left_p)
	_intro_bp_left = VBoxContainer.new()
	_intro_bp_left.add_theme_constant_override("separation", 12)
	bp_left_p.add_child(_intro_bp_left)

	var bp_right_p := PanelContainer.new()
	bp_right_p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bp_right_p.size_flags_stretch_ratio = 1.0
	bp_right_p.add_theme_stylebox_override("panel", UiKit.stylebox(Color(0.11, 0.03, 0.05, 0.90), Color(0.95, 0.30, 0.36, 0.50), 14, 1, 14, 12))
	_intro_step1_box.add_child(bp_right_p)
	_intro_bp_right = VBoxContainer.new()
	_intro_bp_right.add_theme_constant_override("separation", 12)
	bp_right_p.add_child(_intro_bp_right)

	# Step 2：三欄 4×3 地圖區域選點（左監管 ｜ 中 56×42 地圖＋4×3 頭像 ｜ 右 4 求生）
	_intro_step2_box = VBoxContainer.new()
	_intro_step2_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_intro_step2_box.add_theme_constant_override("separation", 10)
	_intro_step2_box.visible = false
	ivb.add_child(_intro_step2_box)

	var dep_body := HBoxContainer.new()
	dep_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	dep_body.add_theme_constant_override("separation", 14)
	_intro_step2_box.add_child(dep_body)

	var dl_p := PanelContainer.new()
	dl_p.custom_minimum_size = Vector2(210, 0)
	dl_p.add_theme_stylebox_override("panel", UiKit.stylebox(Color(0.11, 0.03, 0.05, 0.88), Color(0.95, 0.32, 0.38, 0.52), 14, 1, 12, 12))
	dep_body.add_child(dl_p)
	_intro_deploy_left = VBoxContainer.new()
	_intro_deploy_left.alignment = BoxContainer.ALIGNMENT_CENTER
	_intro_deploy_left.add_theme_constant_override("separation", 10)
	dl_p.add_child(_intro_deploy_left)

	var aspect := AspectRatioContainer.new()
	aspect.ratio = float(StationRules.W) / float(StationRules.H)
	aspect.stretch_mode = AspectRatioContainer.STRETCH_FIT
	aspect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	aspect.size_flags_vertical = Control.SIZE_EXPAND_FILL
	dep_body.add_child(aspect)

	var map_wrap := Control.new()
	map_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	map_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	aspect.add_child(map_wrap)

	var map_tr := TextureRect.new()
	map_tr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	map_tr.texture = UiKit.make_map_texture()
	map_tr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	map_tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	map_tr.stretch_mode = TextureRect.STRETCH_SCALE
	map_wrap.add_child(map_tr)

	_intro_grid = GridContainer.new()
	_intro_grid.columns = 4
	_intro_grid.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_intro_grid.add_theme_constant_override("h_separation", 4)
	_intro_grid.add_theme_constant_override("v_separation", 4)
	map_wrap.add_child(_intro_grid)

	var dr_p := PanelContainer.new()
	dr_p.custom_minimum_size = Vector2(235, 0)
	dr_p.add_theme_stylebox_override("panel", UiKit.stylebox(Color(0.025, 0.060, 0.095, 0.88), Color(0.28, 0.78, 0.95, 0.52), 14, 1, 10, 10))
	dep_body.add_child(dr_p)
	_intro_deploy_right = VBoxContainer.new()
	_intro_deploy_right.alignment = BoxContainer.ALIGNMENT_CENTER
	_intro_deploy_right.add_theme_constant_override("separation", 8)
	dr_p.add_child(_intro_deploy_right)

	_intro_deploy_note = UiKit.label("", 14, Color("fde68a"))
	_intro_deploy_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_intro_deploy_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_intro_step2_box.add_child(_intro_deploy_note)

	var ifoot := HBoxContainer.new()
	ifoot.add_theme_constant_override("separation", 12)
	ivb.add_child(ifoot)
	var i_back := Button.new()
	i_back.text = "← 回選片"
	i_back.custom_minimum_size = Vector2(120, 42)
	UiKit.style_button(i_back, "ghost", UiKit.C_RED, 15)
	i_back.pressed.connect(show_picker)
	ifoot.add_child(i_back)
	ifoot.add_child(UiKit.spacer(8, 0, true))
	_intro_prev_btn = Button.new()
	_intro_prev_btn.text = "← 上一步：BP 禁選"
	_intro_prev_btn.custom_minimum_size = Vector2(190, 42)
	UiKit.style_button(_intro_prev_btn, "secondary", UiKit.C_CYAN, 15)
	_intro_prev_btn.pressed.connect(func(): _open_intro_stage(1))
	ifoot.add_child(_intro_prev_btn)
	_intro_next_btn = Button.new()
	_intro_next_btn.text = "下一步：4×3 區域選點 →"
	_intro_next_btn.custom_minimum_size = Vector2(230, 42)
	UiKit.style_button(_intro_next_btn, "primary", UiKit.C_AMBER, 16)
	_intro_next_btn.pressed.connect(func():
		if _intro_stage == 1:
			_open_intro_stage(2)
		else:
			_open_intro_stage(0)
	)
	ifoot.add_child(_intro_next_btn)

	_refresh_ctrl_styles()

func open_picker() -> void:
	_ensure_built()
	visible = true
	_playing = false
	_picker_overlay.visible = true
	_broadcast_hud.visible = false
	_ctrl_bar.visible = false
	if _ctrl_restore_btn != null:
		_ctrl_restore_btn.visible = false
	_event_panel.visible = false
	_intro_overlay.visible = false
	refresh_list()

func show_picker() -> void:
	open_picker()

func open_file(json_path: String) -> bool:
	_ensure_built()
	visible = true
	if not _load_json(json_path):
		open_picker()
		return false
	_picker_overlay.visible = false
	_broadcast_hud.visible = false
	_ctrl_bar.visible = false
	if _ctrl_restore_btn != null:
		_ctrl_restore_btn.visible = false
	_event_panel.visible = false
	_playing = false
	_open_intro_stage(1)
	_refresh_ctrl_styles()
	return true

func refresh_list() -> void:
	_replays.clear()
	for ch in _list_box.get_children():
		ch.queue_free()
	var base_dir: String = ProjectSettings.globalize_path("res://.playtest/replays")
	var dir := DirAccess.open(base_dir)
	if dir == null:
		_picker_count_lbl.text = "尚無回放檔案（目錄：.playtest/replays）"
		return
	var files: Array[String] = []
	dir.list_dir_begin()
	var fn := dir.get_next()
	while fn != "":
		if not dir.current_is_dir() and fn.ends_with(".json"):
			files.append(fn)
		fn = dir.get_next()
	dir.list_dir_end()
	files.sort()
	files.reverse()

	var highlights: Array = []
	var regulars: Array = []
	for f in files:
		var full := base_dir.path_join(f)
		var fa := FileAccess.open(full, FileAccess.READ)
		if fa == null:
			continue
		var txt := fa.get_as_text()
		fa.close()
		var parsed = JSON.parse_string(txt)
		if not (parsed is Dictionary):
			continue
		var d: Dictionary = parsed
		var item := {"file": f, "path": full, "data": d, "is_hl": f.begins_with("highlight_")}
		if bool(item["is_hl"]):
			highlights.append(item)
		else:
			regulars.append(item)
	highlights.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return str(a["file"]) < str(b["file"])
	)
	_replays.append_array(highlights)
	_replays.append_array(regulars)

	_picker_count_lbl.text = "共找到 %d 場回放（其中 ⭐ 精選名局 %d 場）— 點擊卡片立即以 3D 導播視角播放" % [_replays.size(), highlights.size()]
	if _replays.is_empty():
		_list_box.add_child(UiKit.label("目前還沒有任何回放紀錄，打一局即可自動存檔！", 16, UiKit.C_DIM))
		return

	for item in _replays:
		_list_box.add_child(_make_replay_card(item))

func _make_replay_card(item: Dictionary) -> Button:
	var d: Dictionary = item["data"]
	var meta: Dictionary = d.get("meta", {})
	var sm: Dictionary = d.get("summary", {})
	var stats: Dictionary = sm.get("stats", {})
	var is_hl: bool = bool(item["is_hl"])
	var hl_title: String = str(meta.get("highlight_title", ""))
	var hl_note: String = str(meta.get("highlight_note", ""))
	var out_lbl: String = str(sm.get("outcome_label", "未完賽"))
	if out_lbl == "":
		out_lbl = "中途存檔（%s）" % str(sm.get("save_reason", "partial"))
	var roles_m: Dictionary = meta.get("roles", {})
	var h_id: String = str(roles_m.get("R", "wave_warden"))
	var h_nm: String = str(Roles.hunter_info(h_id)["name"])
	var dur: float = float(sm.get("duration_s", 0.0))
	var md: int = int(sm.get("seal_stones_done", 0))
	var esc: int = int(sm.get("extracted", 0))
	var elim: int = int(sm.get("banished", 0))
	var resc: int = int(stats.get("rescues", 0))
	var anoms: int = int(sm.get("anomaly_count", d.get("anomalies", []).size()))

	var b := Button.new()
	b.custom_minimum_size = Vector2(0, 88 if is_hl else 74)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UiKit.style_button(b, "card_on" if is_hl else "card", UiKit.C_AMBER if is_hl else UiKit.C_CYAN, 15)
	b.pressed.connect(func(): open_file(str(item["path"])))

	var vb := VBoxContainer.new()
	vb.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vb.offset_left = 16; vb.offset_right = -16; vb.offset_top = 8; vb.offset_bottom = -8
	vb.add_theme_constant_override("separation", 3)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(vb)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(top)
	var head_txt := ("⭐ " + hl_title) if hl_title != "" else ("▶ " + str(item["file"]).get_basename())
	top.add_child(UiKit.label(head_txt, 17 if is_hl else 15, UiKit.C_AMBER if is_hl else UiKit.C_TEXT, true))
	var badge := UiKit.label(out_lbl, 14, UiKit.C_MINT if esc >= 3 else (UiKit.C_RED if elim >= 3 else UiKit.C_CYAN), true)
	badge.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	top.add_child(badge)

	var sub := "裁決者：%s｜時長 %s｜封印石 %d/5｜撤離 %d・封逐 %d｜救援 %d 次｜命中 %d｜放板 %d｜異常 %d" % [
		h_nm, UiKit.fmt_time(dur), md, esc, elim, resc, int(stats.get("hits", 0)), int(stats.get("pallets_dropped", 0)), anoms
	]
	vb.add_child(UiKit.label(sub, 13, UiKit.C_DIM))
	if hl_note != "":
		vb.add_child(UiKit.label("導播看點：" + hl_note, 13, Color("fde68a")))
	return b

func _load_json(json_path: String) -> bool:
	var fa := FileAccess.open(json_path, FileAccess.READ)
	if fa == null:
		return false
	var parsed = JSON.parse_string(fa.get_as_text())
	fa.close()
	if not (parsed is Dictionary):
		return false
	var frames: Variant = parsed.get("frames", [])
	var events: Variant = parsed.get("events", [])
	var meta_raw: Variant = parsed.get("meta", {})
	if not frames is Array or frames.is_empty() or not events is Array or not meta_raw is Dictionary:
		return false
	if not frames[0] is Dictionary or not frames.back() is Dictionary:
		return false
	var meta: Dictionary = meta_raw
	var map_id := str(meta.get("map_id", "legacy"))
	if map_id not in ["legacy", "town_v01", "town_v02"]:
		return false
	var roles_m: Dictionary = meta.get("roles", {})
	var h_role: String = str(roles_m.get("R", "wave_warden"))
	var s_roles: Array = [
		str(roles_m.get("S1", "revenant")),
		str(roles_m.get("S2", "rockwall_guardian")),
		str(roles_m.get("S3", "knight")),
		str(roles_m.get("S4", "base_runner"))
	]
	var next_state := StationRules.create_match({
		"map_id": map_id,
		"seed": int(meta.get("seed", 1)),
		"basement": str(meta.get("active_basement", "nw")),
		"hunter_role": h_role,
		"hunter_trait": str(meta.get("hunter_trait", "blink")),
		"survivor_roles": s_roles
	})
	if next_state.is_empty():
		return false
	if meta.has("map_size") or map_id != "legacy":
		var dims: Variant = meta.get("map_size")
		var map: Dictionary = next_state.get("match_map", {})
		if not dims is Array or dims.size() != 2:
			return false
		if dims[0] != map.get("width", StationRules.W) or dims[1] != map.get("height", StationRules.H):
			return false
	_cur_data = parsed
	_frames = frames
	_events = events
	_cur_state = next_state
	_cur_state["spawn_preset"] = str(meta.get("spawn_preset", "GRID12"))
	_cur_state["grid_deploy"] = meta.get("grid_deploy", {})
	# 同步天賦資訊到 _cur_state 以便右側 POV 卡片顯示大天賦圖標
	var talents_m: Dictionary = meta.get("talents", {})
	for sid in ["S1", "S2", "S3", "S4"]:
		var sp := StationRules.get_player(_cur_state, sid)
		if not sp.is_empty() and talents_m.has(sid):
			var tm: Dictionary = talents_m[sid]
			sp["talent_preset"] = str(tm.get("preset", sp.get("talent_preset", "39")))
			if tm.has("majors") and tm["majors"] is Array and (tm["majors"] as Array).size() > 0:
				sp["talents_major"] = (tm["majors"] as Array).duplicate()
			if tm.has("minors") and tm["minors"] is Array:
				sp["talents_minor"] = (tm["minors"] as Array).duplicate()

	_populate_intro_screens(meta)
	_rebuild_pov_cards()
	_duration = maxf(float(_frames.back().get("t", 1.0)), 1.0)
	_play_t = 0.0
	_ev_cursor = 0
	_last_ev_t = -1.0
	_last_atk_seq = 0
	_pending_atk_fx = false
	_pending_fx_events.clear()
	_speed = 1.0
	_cam_target = "overview"
	_slider.max_value = _duration
	_slider.value = 0.0
	var hl_t: String = str(meta.get("highlight_title", ""))
	_title_lbl.text = hl_t if hl_t != "" else str(_cur_data.get("summary", {}).get("outcome_label", "對局重播"))
	_apply_frame_at(0.0)
	replay_loaded.emit(_cur_state)
	return true

func is_playing_view() -> bool:
	return visible and not _picker_overlay.visible and _intro_stage == 0 and not _frames.is_empty()

func step_playback(dt: float) -> Dictionary:
	if not is_playing_view():
		return {}
	if _standby_t > 0.0 and _playing and not _dragging_slider:
		_standby_t = maxf(0.0, _standby_t - dt)
		_time_lbl.text = "⏳ 待機 %.0fs" % ceilf(_standby_t)
		_apply_frame_at(_play_t)
		if _event_label != null:
			_event_label.text = "⏳ 回放準備就緒 — %.0f 秒後開始演繹對局…" % ceilf(_standby_t)
		return _cur_state
	if _playing and not _dragging_slider:
		_play_t += dt * _speed
		if _play_t >= _duration:
			_play_t = _duration
			_playing = false
			_refresh_ctrl_styles()
	if not _dragging_slider:
		_slider.set_value_no_signal(_play_t)
	_time_lbl.text = "%s / %s" % [UiKit.fmt_time(_play_t), UiKit.fmt_time(_duration)]
	_apply_frame_at(_play_t)
	_collect_fired_events(_play_t)
	_update_event_feed(_play_t)
	return _cur_state

func sync_broadcast_hud(state: Dictionary) -> void:
	if _broadcast_hud == null or not _broadcast_hud.visible or state.is_empty():
		return
	var cfg: Dictionary = state["config"]
	var need_m: int = int(cfg["machines_needed"])
	var done_m: int = int(state.get("machines_done", 0))
	var rem_m: int = maxi(0, need_m - done_m)
	var esc_c: int = int(state.get("escaped", 0))
	var elim_c: int = int(state.get("eliminated", 0))
	var hatch_open: bool = bool(state.get("hatch", {}).get("open", false)) or (esc_c + elim_c >= 3 and done_m >= 2)
	var top_txt := ("⚡ 傳送陣已通電！" if rem_m == 0 else "剩餘 %d 座封印石" % rem_m)
	top_txt += " ｜ 裂隙：" + ("已開啟" if hatch_open else "未開啟")
	top_txt += " ｜ 撤離 %d・封逐 %d" % [esc_c, elim_c]
	if _standby_t > 0.0:
		top_txt = "⏳ 待機 %.0fs ｜ " % ceilf(_standby_t) + top_txt
	_top_pill_lbl.text = top_txt

	# 更新左側 7 台封印石進度條
	var decode_t: float = maxf(float(cfg["machine_decode_time"]), 1.0)
	var machines: Array = state.get("machines", [])
	for mi in range(mini(machines.size(), _mach_rows.size())):
		var m: Dictionary = machines[mi]
		var r: Dictionary = _mach_rows[mi]
		var done: bool = bool(m.get("done", false))
		var workers: int = int(m.get("workers", 0))
		var ratio: float = 1.0 if done else clampf(float(m.get("progress", 0.0)) / decode_t, 0.0, 1.0)
		var pb: ProgressBar = r["bar"]
		pb.value = ratio
		var fill_c: Color = Color("34d399") if done else (Color("38bdf8") if workers > 0 else Color("f59e0b"))
		pb.add_theme_stylebox_override("fill", UiKit.stylebox(fill_c, Color(0, 0, 0, 0), 6, 0, 0, 0))
		var pct_l: Label = r["pct"]
		pct_l.text = "✓" if done else ("%d%%" % int(round(ratio * 100.0)))
		pct_l.add_theme_color_override("font_color", Color("6ee7b7") if done else (Color("7dd3fc") if workers > 0 else UiKit.C_DIM))
		var nm_l: Label = r["name"]
		nm_l.text = ("⚡M%d" if workers > 0 and not done else "◆ M%d") % (mi + 1)
		nm_l.add_theme_color_override("font_color", Color("7dd3fc") if workers > 0 and not done else (Color("6ee7b7") if done else UiKit.C_TEXT))

	# 更新右側 4+1 POV 卡片（狀態、拘束/威壓條、道具/技能 CD、大天賦圖標）
	var chair_max: float = maxf(float(cfg["chair_time"]), 1.0)
	for aid in _pov_cards:
		var c: Dictionary = _pov_cards[aid]
		var p := StationRules.get_player(state, str(aid))
		if p.is_empty():
			continue
		var is_h: bool = bool(c["is_h"])
		var is_sel: bool = (_cam_target == str(aid))
		var card: PanelContainer = c["panel"]
		var bg_c := Color(0.16, 0.05, 0.08, 0.90) if is_h else Color(0.035, 0.075, 0.115, 0.88)
		var bd_c := Color("facc15") if is_sel else (Color(0.95, 0.32, 0.40, 0.62) if is_h else Color(0.32, 0.78, 0.95, 0.42))
		card.add_theme_stylebox_override("panel", UiKit.stylebox(bg_c, bd_c, 10, 2 if is_sel else 1, 7, 5))

		var st_l: Label = c["state_lbl"]
		var sk_l: Label = c["skill_lbl"]
		var tl_l: Label = c["talent_lbl"]
		var bar: ProgressBar = c["bar"]

		if is_h:
			var tier: int = int(p.get("presence_tier", 0))
			var pres: float = float(p.get("presence", 0.0))
			st_l.text = ["0階", "一階", "二階"][clampi(tier, 0, 2)]
			st_l.add_theme_color_override("font_color", Color("ff4d6d") if tier >= 2 else (Color("facc15") if tier == 1 else Color("7dd3fc")))
			bar.visible = true
			bar.value = clampf(pres / 2500.0, 0.0, 1.0)
			var tr_id: String = str(p.get("trait_id", "blink"))
			var tr_b: Dictionary = UiKit.trait_badge_info(tr_id)
			var tr_cd: float = float(p.get("trait_cd", 0.0))
			var tr_s := "%s%s:%s" % [str(tr_b["icon"]), str(tr_b["short"]), ("%.0fs" % tr_cd) if tr_cd > 0.1 else "就緒"]
			var cid_h: String = str(c["cid"])
			if cid_h == "wave_warden":
				var qi_v: float = float(p.get("qi", 0.0))
				var zw_cd: float = float(p.get("zone_wave_cd", 0.0))
				sk_l.text = "🌊 氣%.1f ｜ 烈波:%s" % [qi_v, ("%.0fs" % zw_cd) if zw_cd > 0.1 else "就緒"]
			else:
				var d_cd: float = float(p.get("dash_cd", 0.0))
				var h_cd: float = float(p.get("head_cd", 0.0))
				sk_l.text = "🐺 飛掠:%s ｜ 分頭:%s" % [("就緒" if d_cd <= 0.1 else "%.0fs" % d_cd), ("就緒" if h_cd <= 0.1 else "%.0fs" % h_cd)]
			tl_l.text = tr_s + (" ｜ 👁跟拍中" if is_sel else "")
			tl_l.add_theme_color_override("font_color", tr_b["color"])
		else:
			var st_s: String = str(p.get("state", "healthy"))
			var hp_v: float = float(p.get("hp", 2.0))
			var ct_v: float = float(p.get("chair_time", 0.0))
			var og_t: float = float(p.get("oath_guard_t", 0.0))
			var bur: bool = bool(p.get("burrowed", false))
			var bas: bool = bool(p.get("on_bastion", false))
			var st_icon: TextureRect = c["state_icon"]
			st_icon.visible = true
			st_icon.texture = UiKit.status_medallion(st_s, hp_v, clampf(ct_v / chair_max, 0.0, 1.0), og_t > 0.1, bur, bas)
			# 用圓形剪影圖標取代文字，僅在拘束時顯示簡短剩餘秒數
			if st_s == "chaired":
				st_l.text = "%ds" % maxi(0, int(ceil(chair_max - ct_v)))
				st_l.add_theme_color_override("font_color", Color("ff4d6d"))
			else:
				st_l.text = ""

			bar.visible = (ct_v > 0.05 and st_s != "eliminated" and st_s != "escaped")
			if bar.visible:
				bar.value = clampf(ct_v / chair_max, 0.0, 1.0)

			sk_l.text = _format_surv_skill_cd(p)

			# 大天賦徽章列（含搏命倒數／飛輪 CD）
			var majors: Array = p.get("talents_major", [])
			var t_parts: Array[String] = []
			for mj in majors:
				var mjs := str(mj)
				var tb := UiKit.talent_badge_info(mjs)
				var extra := ""
				if mjs == "oath_guard":
					if og_t > 0.1:
						extra = "(%.0fs!)" % og_t
					elif bool(p.get("oath_guard_used", false)):
						extra = "(已用)"
				elif mjs == "phase_step":
					var ph_cd: float = float(p.get("phase_cd", 0.0))
					if ph_cd > 0.1:
						extra = "(%.0fs)" % ph_cd
				t_parts.append("%s%s%s" % [str(tb["icon"]), str(tb["short"]), extra])
			tl_l.text = "  ".join(t_parts) + (" ｜ 👁跟拍" if is_sel else "")
			tl_l.add_theme_color_override("font_color", Color("fbbf24") if og_t > 0.1 else UiKit.C_DIM)

	if _minimap != null and _minimap_panel.visible:
		_minimap.set_state(state, "spectator")

func _format_surv_skill_cd(p: Dictionary) -> String:
	var cid: String = str(p.get("char_id", "base_runner"))
	var sc: float = float(p.get("_rep_sc", -1.0))
	var sc2: float = float(p.get("_rep_sc2", -1.0))
	var scd: float = float(p.get("_rep_scd", 0.0))
	var cd_s := ("%.0fs" % scd) if scd > 0.1 else "就緒"
	match cid:
		"revenant":
			var stf_n: int = int(sc) if sc >= 0.0 else int(p.get("staff_charges", 2))
			var bur_n: int = int(sc2) if sc2 >= 0.0 else int(p.get("burrow_charges", 2))
			return "☠ 法杖×%d ｜ 埋地×%d (%s)" % [stf_n, bur_n, cd_s]
		"rockwall_guardian":
			var st_n: float = sc if sc >= 0.0 else float(p.get("stomp_charges", 2.0))
			return "⛰ 踐踏%.1f ｜ 土堡:%s" % [st_n, cd_s]
		"knight":
			var stm: float = sc if sc >= 0.0 else float(p.get("stamina", 1.5))
			var sl_s := ("%.0fs" % sc2) if sc2 > 0.1 else "就緒"
			return "⚔ 精力%.1f ｜ 盾:%s 斬:%s" % [stm, cd_s, sl_s]
		"gale_feather":
			var gf_n: int = int(sc) if sc >= 0.0 else int(p.get("gale_charges", 3))
			return "🪽 旋風×%d ｜ CD:%s" % [gf_n, cd_s]
		"sage":
			var sg_n: int = int(sc) if sc >= 0.0 else int(p.get("sage_charges", 1))
			return "🃏 律動×%d ｜ CD:%s" % [sg_n, cd_s]
		"ascetic":
			var ab: float = sc if sc >= 0.0 else float(p.get("ascetic_bars", 0.0))
			return "📿 業力%.1f ｜ 灌注:%s" % [ab, cd_s]
		_:
			return "🏃 標準破陣者"

func consume_fired_events() -> Array:
	if _pending_fx_events.is_empty():
		return []
	var out: Array = _pending_fx_events.duplicate()
	_pending_fx_events.clear()
	return out

func consume_attack_trigger() -> bool:
	if not _pending_atk_fx:
		return false
	_pending_atk_fx = false
	return true

func _collect_fired_events(t: float) -> void:
	if t < _last_ev_t - 0.05:
		_ev_cursor = 0
		while _ev_cursor < _events.size() and float(_events[_ev_cursor].get("time", 0.0)) < t - 0.15:
			_ev_cursor += 1
		_pending_fx_events.clear()
	elif t - _last_ev_t > 1.5 and _last_ev_t >= 0.0:
		while _ev_cursor < _events.size() and float(_events[_ev_cursor].get("time", 0.0)) < t - 0.15:
			_ev_cursor += 1
	_last_ev_t = t
	while _ev_cursor < _events.size() and float(_events[_ev_cursor].get("time", 0.0)) <= t:
		_pending_fx_events.append(_events[_ev_cursor])
		_ev_cursor += 1

func get_cam_focus_world(tile: float) -> Vector3:
	if _cur_state.is_empty():
		return Vector3(28.0 * tile, 0.0, 21.0 * tile)
	if _cam_target != "overview":
		var tp := StationRules.get_player(_cur_state, _cam_target)
		if not tp.is_empty():
			return Vector3(float(tp["x"]) * tile, StationRules.elevation_at(float(tp["x"]), float(tp["y"])), float(tp["y"]) * tile)
	var reg := StationRules.regulator_of(_cur_state)
	return Vector3(float(reg["x"]) * tile, 0.0, float(reg["y"]) * tile)

func get_cam_facing() -> float:
	if _cur_state.is_empty() or _cam_target == "overview":
		return 0.0
	var tp := StationRules.get_player(_cur_state, _cam_target)
	return float(tp.get("facing", 0.0)) if not tp.is_empty() else 0.0

func get_cam_target() -> String:
	return _cam_target

func is_true_pov_fog() -> bool:
	return _true_pov_fog

func select_portrait(actor_id: String) -> void:
	if _cam_target == actor_id:
		_set_cam("overview")
	else:
		_set_cam(actor_id)

func toggle_true_pov() -> void:
	_true_pov_fog = not _true_pov_fog
	_refresh_ctrl_styles()

func toggle_log() -> void:
	_show_log = not _show_log
	if _event_panel != null:
		_event_panel.visible = _show_log and is_playing_view()
	_refresh_ctrl_styles()

func toggle_ctrl_bar() -> void:
	_ctrl_hidden = not _ctrl_hidden
	var active := is_playing_view()
	if _ctrl_bar != null:
		_ctrl_bar.visible = active and not _ctrl_hidden
	if _ctrl_restore_btn != null:
		_ctrl_restore_btn.visible = active and _ctrl_hidden

func _open_intro_stage(stage: int) -> void:
	_intro_stage = stage
	if _intro_overlay == null:
		return
	if stage == 0:
		_intro_overlay.visible = false
		_broadcast_hud.visible = true
		_ctrl_bar.visible = not _ctrl_hidden
		if _ctrl_restore_btn != null:
			_ctrl_restore_btn.visible = _ctrl_hidden
		_event_panel.visible = _show_log
		_minimap_panel.visible = _show_minimap
		_standby_t = 5.0
		_playing = true
		_refresh_ctrl_styles()
		return
	_playing = false
	_broadcast_hud.visible = false
	_ctrl_bar.visible = false
	if _ctrl_restore_btn != null:
		_ctrl_restore_btn.visible = false
	_event_panel.visible = false
	_intro_overlay.visible = true
	_intro_step1_box.visible = (stage == 1)
	_intro_step2_box.visible = (stage == 2)
	_intro_prev_btn.visible = (stage == 2)
	if stage == 1:
		_intro_title_lbl.text = "賽前 BP（1 / 2）｜雙方禁用、角色頭像、大天賦與輔助特質"
		_intro_next_btn.text = "下一步：4×3 區域選點圖 →"
	else:
		_intro_title_lbl.text = "區域選點（2 / 2）｜永夜小鎮 4×3 雙方最終落點揭曉"
		_intro_next_btn.text = "▶ 開始播放 3D 對局"

func _populate_intro_screens(meta: Dictionary) -> void:
	if _intro_bp_left == null or _intro_bp_right == null or _intro_grid == null:
		return
	for ch in _intro_bp_left.get_children(): ch.queue_free()
	for ch in _intro_bp_right.get_children(): ch.queue_free()
	for ch in _intro_deploy_left.get_children(): ch.queue_free()
	for ch in _intro_deploy_right.get_children(): ch.queue_free()
	for ch in _intro_grid.get_children(): ch.queue_free()

	var roles_m: Dictionary = meta.get("roles", {})
	var talents_m: Dictionary = meta.get("talents", {})
	var h_id: String = str(roles_m.get("R", "wave_warden"))
	var h_inf: Dictionary = Roles.hunter_info(h_id)
	var tr_id: String = str(meta.get("hunter_trait", "blink"))
	var tr_b: Dictionary = UiKit.trait_badge_info(tr_id)
	var bo1_raw = meta.get("bo1", null)
	var surv_bans: Array = []
	var hunt_bans: Array = []
	if bo1_raw is Dictionary and not (bo1_raw as Dictionary).is_empty():
		surv_bans = bo1_raw.get("survivor_bans", [])
		hunt_bans = bo1_raw.get("hunter_bans", [])

	# ── Step 1 左半邊：破陣者陣營（上方：禁用的監管者 ｜ 下方：4 名求生者頭像＋職業＋大天賦圖標） ──
	var l_hdr := HBoxContainer.new()
	l_hdr.add_theme_constant_override("separation", 10)
	_intro_bp_left.add_child(l_hdr)
	l_hdr.add_child(UiKit.label("✦ 破陣者陣營（Survivors）", 20, UiKit.C_CYAN, true))
	l_hdr.add_child(UiKit.spacer(8, 0, true))
	l_hdr.add_child(UiKit.label("🚫 禁用裁決者：", 14, Color("fca5a5"), true))
	if surv_bans.is_empty():
		l_hdr.add_child(UiKit.label("無禁用", 13, UiKit.C_DIM))
	else:
		for sb_id in surv_bans:
			var sbs := str(sb_id)
			var bchip := HBoxContainer.new()
			bchip.add_theme_constant_override("separation", 6)
			bchip.add_child(UiKit.make_portrait_box(sbs, 40, Color("ef4444"), true))
			bchip.add_child(UiKit.label(str(Roles.hunter_info(sbs)["name"]), 14, Color("fca5a5"), true))
			l_hdr.add_child(bchip)

	_intro_bp_left.add_child(UiKit.hsep(Color(0.28, 0.78, 0.95, 0.25), 1))

	var s_grid := HBoxContainer.new()
	s_grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	s_grid.add_theme_constant_override("separation", 10)
	_intro_bp_left.add_child(s_grid)

	for sid in ["S1", "S2", "S3", "S4"]:
		var cid: String = str(roles_m.get(sid, "base_runner"))
		var sinf: Dictionary = Roles.survivor_info(cid)
		var t_raw: Dictionary = talents_m.get(sid, {})
		var preset_id: String = str(t_raw.get("preset", Talents.default_preset_for_role(cid)))
		var pre: Dictionary = Talents.TALENT_PRESETS.get(preset_id, Talents.TALENT_PRESETS["39"])
		var majors: Array = t_raw.get("majors", pre["majors"])
		if majors.is_empty():
			majors = pre["majors"]
		var min_arr: Array = t_raw.get("minors", pre["minors"])
		var min_zh: Array[String] = []
		for mn in min_arr:
			min_zh.append(str(MINOR_ZH.get(str(mn), str(mn))))

		var sc := PanelContainer.new()
		sc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sc.add_theme_stylebox_override("panel", UiKit.stylebox(Color(0.03, 0.08, 0.13, 0.92), Color(0.28, 0.78, 0.95, 0.58), 12, 1, 10, 10))
		var sv := VBoxContainer.new()
		sv.alignment = BoxContainer.ALIGNMENT_CENTER
		sv.add_theme_constant_override("separation", 8)
		sc.add_child(sv)

		var sl_id := UiKit.label(sid, 13, UiKit.C_CYAN, true)
		sl_id.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		sv.add_child(sl_id)

		var pw := CenterContainer.new()
		pw.add_child(UiKit.make_portrait_box(cid, 82, UiKit.C_CYAN))
		sv.add_child(pw)

		var sn := UiKit.label(str(sinf["name"]), 20, UiKit.C_TEXT, true)
		sn.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		sv.add_child(sn)

		var stg := UiKit.label(str(sinf["tag"]), 11, Color("7dd3fc"))
		stg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		sv.add_child(stg)

		sv.add_child(UiKit.hsep(Color(1, 1, 1, 0.12), 1))

		# 大天賦圖標徽章（♥大心臟 / 🛡搏命 / ⚡雙彈 / 🌀飛輪）
		var mj_vb := VBoxContainer.new()
		mj_vb.add_theme_constant_override("separation", 5)
		for mj in majors:
			var pill_wrap := CenterContainer.new()
			pill_wrap.add_child(UiKit.make_talent_pill(str(mj), 12))
			mj_vb.add_child(pill_wrap)
		sv.add_child(mj_vb)

		var ml := UiKit.label("・".join(min_zh), 11, UiKit.C_DIM)
		ml.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		ml.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		sv.add_child(ml)

		s_grid.add_child(sc)

	# ── Step 1 右半邊：裁決者陣營（上方：禁用的破陣者 ｜ 下方：裁決者頭像＋職業＋單一輔助特質） ──
	var r_hdr := VBoxContainer.new()
	r_hdr.add_theme_constant_override("separation", 6)
	_intro_bp_right.add_child(r_hdr)
	r_hdr.add_child(UiKit.label("☠ 裁決者陣營（Hunter）", 20, Color("fca5a5"), true))
	var hb_row := HBoxContainer.new()
	hb_row.add_theme_constant_override("separation", 8)
	hb_row.add_child(UiKit.label("🚫 禁用破陣者：", 14, Color("fca5a5"), true))
	if hunt_bans.is_empty():
		hb_row.add_child(UiKit.label("無禁用", 13, UiKit.C_DIM))
	else:
		for hb_id in hunt_bans:
			var hbs := str(hb_id)
			var bchip2 := HBoxContainer.new()
			bchip2.add_theme_constant_override("separation", 5)
			bchip2.add_child(UiKit.make_portrait_box(hbs, 38, Color("ef4444"), true))
			bchip2.add_child(UiKit.label(str(Roles.survivor_info(hbs)["name"]), 13, Color("fca5a5"), true))
			hb_row.add_child(bchip2)
	r_hdr.add_child(hb_row)

	_intro_bp_right.add_child(UiKit.hsep(Color(0.95, 0.30, 0.36, 0.28), 1))

	var h_card := PanelContainer.new()
	h_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	h_card.add_theme_stylebox_override("panel", UiKit.stylebox(Color(0.16, 0.04, 0.06, 0.92), Color(0.95, 0.32, 0.40, 0.70), 14, 2, 18, 16))
	var h_vb := VBoxContainer.new()
	h_vb.alignment = BoxContainer.ALIGNMENT_CENTER
	h_vb.add_theme_constant_override("separation", 10)
	h_card.add_child(h_vb)

	var hpw := CenterContainer.new()
	hpw.add_child(UiKit.make_portrait_box(h_id, 118, Color("ff4d6d")))
	h_vb.add_child(hpw)

	var hnm := UiKit.label(str(h_inf["name"]), 28, UiKit.C_TEXT, true)
	hnm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	h_vb.add_child(hnm)

	var htg := UiKit.label(str(h_inf["tag"]), 14, Color("fda4af"))
	htg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	h_vb.add_child(htg)

	h_vb.add_child(UiKit.hsep(Color(1, 1, 1, 0.14), 1))

	var tc: Color = tr_b["color"]
	var tr_panel := PanelContainer.new()
	tr_panel.add_theme_stylebox_override("panel", UiKit.stylebox(Color(tc.r, tc.g, tc.b, 0.18), Color(tc.r, tc.g, tc.b, 0.80), 10, 1, 14, 10))
	var tr_vb := VBoxContainer.new()
	tr_vb.add_theme_constant_override("separation", 4)
	tr_panel.add_child(tr_vb)
	var tr_t1 := UiKit.label("輔助特質：%s %s" % [str(tr_b["icon"]), str(tr_b["short"])], 18, tc.lightened(0.2), true)
	tr_t1.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tr_vb.add_child(tr_t1)
	var tr_t2 := UiKit.label(str(tr_b["cd_str"]), 13, UiKit.C_TEXT, true)
	tr_t2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tr_vb.add_child(tr_t2)
	h_vb.add_child(tr_panel)
	_intro_bp_right.add_child(h_card)

	# ── Step 2：三欄 4×3 地圖選點（左監管 ｜ 中地圖疊 4×3 職業頭像 ｜ 右 4 求生） ──
	var sp: Dictionary = meta.get("initial_spawns", {})
	var cell_tokens: Array = []
	for _i in range(12):
		cell_tokens.append([])
	var actor_cells: Dictionary = {}
	for k in ["S1", "S2", "S3", "S4", "R"]:
		if sp.has(k):
			var d: Dictionary = sp[k]
			var idx: int = Roles.cell_of_pos(float(d["x"]), float(d["y"]))
			if idx >= 0 and idx < 12:
				(cell_tokens[idx] as Array).append(k)
				actor_cells[k] = idx

	# Step 2 左欄：裁決者
	_intro_deploy_left.add_child(UiKit.label("☠ 裁決者", 14, Color("fca5a5"), true))
	var d_hpw := CenterContainer.new()
	d_hpw.add_child(UiKit.make_portrait_box(h_id, 90, Color("ff4d6d")))
	_intro_deploy_left.add_child(d_hpw)
	var d_hn := UiKit.label(str(h_inf["name"]), 22, UiKit.C_TEXT, true)
	d_hn.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_intro_deploy_left.add_child(d_hn)
	var d_tr := UiKit.label("%s %s\n%s" % [str(tr_b["icon"]), str(tr_b["short"]), str(tr_b["cd_str"])], 12, tc.lightened(0.2), true)
	d_tr.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_intro_deploy_left.add_child(d_tr)
	var h_cell_i: int = int(actor_cells.get("R", -1))
	var d_hc := UiKit.label("反選落點：" + (Roles.cell_label(h_cell_i) if h_cell_i >= 0 else "未知"), 13, Color("fde68a"), true)
	d_hc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_intro_deploy_left.add_child(d_hc)

	# Step 2 右欄：4 名破陣者
	_intro_deploy_right.add_child(UiKit.label("✦ 破陣者陣容", 14, UiKit.C_CYAN, true))
	for sid2 in ["S1", "S2", "S3", "S4"]:
		var cid2: String = str(roles_m.get(sid2, "base_runner"))
		var sinf2: Dictionary = Roles.survivor_info(cid2)
		var t_raw2: Dictionary = talents_m.get(sid2, {})
		var pre2: Dictionary = Talents.TALENT_PRESETS.get(str(t_raw2.get("preset", Talents.default_preset_for_role(cid2))), Talents.TALENT_PRESETS["39"])
		var majors2: Array = t_raw2.get("majors", pre2["majors"])
		if majors2.is_empty(): majors2 = pre2["majors"]
		var sc2 := PanelContainer.new()
		sc2.add_theme_stylebox_override("panel", UiKit.stylebox(Color(0.04, 0.09, 0.14, 0.90), Color(0.28, 0.78, 0.95, 0.45), 10, 1, 8, 6))
		var shb2 := HBoxContainer.new()
		shb2.add_theme_constant_override("separation", 8)
		sc2.add_child(shb2)
		shb2.add_child(UiKit.make_portrait_box(cid2, 48, UiKit.C_CYAN))
		var svb2 := VBoxContainer.new()
		svb2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		svb2.add_theme_constant_override("separation", 3)
		shb2.add_child(svb2)
		var ci_s: int = int(actor_cells.get(sid2, -1))
		var ctag := ("｜" + Roles.cell_label(ci_s).substr(0, 2)) if ci_s >= 0 else ""
		svb2.add_child(UiKit.label("%s %s%s" % [sid2, str(sinf2["name"]), ctag], 13, UiKit.C_TEXT, true))
		var thb2 := HBoxContainer.new()
		thb2.add_theme_constant_override("separation", 4)
		for mj2 in majors2:
			thb2.add_child(UiKit.make_talent_pill(str(mj2), 10))
		svb2.add_child(thb2)
		_intro_deploy_right.add_child(sc2)

	# Step 2 中央：地圖上 4×3 格子顯示職業頭像！
	for ci in range(12):
		var toks: Array = cell_tokens[ci]
		var has_r: bool = ("R" in toks)
		var has_s: bool = (toks.size() > (1 if has_r else 0))
		var bg_c := Color(0.62, 0.12, 0.18, 0.65) if has_r else (Color(0.06, 0.34, 0.48, 0.58) if has_s else Color(0.04, 0.06, 0.10, 0.30))
		var bd_c := Color("ff4d6d") if has_r else (Color("38bdf8") if has_s else Color(0.85, 0.92, 1.0, 0.25))
		var cell_p := PanelContainer.new()
		cell_p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell_p.size_flags_vertical = Control.SIZE_EXPAND_FILL
		cell_p.add_theme_stylebox_override("panel", UiKit.stylebox(bg_c, bd_c, 8, 2, 4, 4))
		var cvb := VBoxContainer.new()
		cvb.alignment = BoxContainer.ALIGNMENT_CENTER
		cvb.add_theme_constant_override("separation", 4)
		cell_p.add_child(cvb)
		var cl := UiKit.label(Roles.cell_label(ci), 11, Color("e2e8f0"), true)
		cl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cvb.add_child(cl)
		if not toks.is_empty():
			var icon_row := HBoxContainer.new()
			icon_row.alignment = BoxContainer.ALIGNMENT_CENTER
			icon_row.add_theme_constant_override("separation", 4)
			cvb.add_child(icon_row)
			var disp: Array[String] = []
			for tk in toks:
				var tks := str(tk)
				var tk_cid := h_id if tks == "R" else str(roles_m.get(tks, "base_runner"))
				icon_row.add_child(UiKit.make_portrait_box(tk_cid, 40, Color("ff4d6d") if tks == "R" else UiKit.C_CYAN))
				if tks == "R":
					disp.append("☠ " + str(h_inf["name"]))
				else:
					disp.append("%s %s" % [tks, str(Roles.survivor_info(tk_cid)["name"])])
			var dl := UiKit.label("\n".join(disp), 11, Color("fecdd3") if has_r else Color("e0f2fe"), true)
			dl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			cvb.add_child(dl)
		_intro_grid.add_child(cell_p)

	var gd: Dictionary = meta.get("grid_deploy", {})
	var base_zh := "西北深淵地下室" if str(meta.get("active_basement", "nw")) == "nw" else "東南深淵地下室"
	_intro_deploy_note.text = "本局啟用地下室：%s ｜ 破陣者先選 4 格（裁決者盲選未知身分）→ 裁決者反選 %s 後雙方揭曉完整角色落點！" % [base_zh, str(gd.get("hunter_label", "對角佈陣"))]

func is_overview_cam() -> bool:
	return _cam_target == "overview"

func wants_minimap() -> bool:
	return _show_minimap

func toggle_play() -> void:
	if _play_t >= _duration - 0.05:
		_play_t = 0.0
	_playing = not _playing
	_refresh_ctrl_styles()

func seek_rel(delta_s: float) -> void:
	_play_t = clampf(_play_t + delta_s, 0.0, _duration)
	_slider.set_value_no_signal(_play_t)

func toggle_minimap() -> void:
	_show_minimap = not _show_minimap
	if _minimap_panel != null:
		_minimap_panel.visible = _show_minimap and is_playing_view()
	_refresh_ctrl_styles()

func _set_speed(sp: float) -> void:
	_speed = sp
	_refresh_ctrl_styles()

func _set_cam(c: String) -> void:
	_cam_target = c
	_refresh_ctrl_styles()

func _refresh_ctrl_styles() -> void:
	if _play_btn != null:
		_play_btn.text = "⏸ 暫停" if _playing else "▶ 播放"
	if _log_btn != null:
		_log_btn.text = "📜 日誌:開" if _show_log else "📜 日誌:關"
		UiKit.style_button(_log_btn, "tab_on" if _show_log else "tab", UiKit.C_AMBER, 12)
	if _map_btn != null:
		_map_btn.text = "🗺 小地圖:開" if _show_minimap else "🗺 小地圖:關"
		UiKit.style_button(_map_btn, "tab_on" if _show_minimap else "tab", UiKit.C_MINT, 12)
	if _pov_btn != null:
		_pov_btn.text = "👁 真實視野" if _true_pov_fog else "👁 上帝透視"
		UiKit.style_button(_pov_btn, "tab_on" if _true_pov_fog else "tab", UiKit.C_AMBER, 12)
	if _deploy_btn != null:
		UiKit.style_button(_deploy_btn, "tab_on" if _intro_stage != 0 else "tab", UiKit.C_AMBER, 12)
	for sp_v in _spd_btns:
		UiKit.style_button(_spd_btns[sp_v], "tab_on" if absf(float(sp_v) - _speed) < 0.05 else "tab", UiKit.C_AMBER, 12)
	for ck in _cam_btns:
		UiKit.style_button(_cam_btns[ck], "tab_on" if str(ck) == _cam_target else "tab", UiKit.C_CYAN, 12)

func _apply_frame_at(t: float) -> void:
	if _frames.is_empty() or _cur_state.is_empty():
		return
	var lo := 0
	var hi := _frames.size() - 1
	while lo < hi:
		var mid := (lo + hi + 1) >> 1
		if float(_frames[mid].get("t", 0.0)) <= t:
			lo = mid
		else:
			hi = mid - 1
	var f0: Dictionary = _frames[lo]
	var f1: Dictionary = _frames[mini(lo + 1, _frames.size() - 1)]
	var t0: float = float(f0.get("t", 0.0))
	var t1: float = float(f1.get("t", t0))
	var alpha: float = clampf((t - t0) / maxf(t1 - t0, 1e-4), 0.0, 1.0) if t1 > t0 + 1e-4 else 0.0

	_cur_state["time"] = t
	var p0_list: Array = f0.get("p", [])
	var p1_list: Array = f1.get("p", [])
	var esc_cnt := 0
	var elim_cnt := 0
	for i in range(mini(p0_list.size(), _cur_state["players"].size())):
		var a: Dictionary = p0_list[i]
		var b: Dictionary = p1_list[i] if i < p1_list.size() else a
		var dst: Dictionary = _cur_state["players"][i]
		var x0: float = float(a.get("x", dst["x"]))
		var y0: float = float(a.get("y", dst["y"]))
		var x1: float = float(b.get("x", x0))
		var y1: float = float(b.get("y", y0))
		var jump_d: float = Vector2(x1 - x0, y1 - y0).length()
		var act_s_pre: String = str(a.get("act", ""))
		var dt_seg: float = maxf(t1 - t0, 0.02)
		if act_s_pre == "vault_window" or act_s_pre == "vault_pallet":
			dst["x"] = x0
			dst["y"] = y0
			dst["vx"] = 0.0
			dst["vy"] = 0.0
		elif jump_d > 3.6:
			dst["x"] = x0 if alpha < 0.99 else x1
			dst["y"] = y0 if alpha < 0.99 else y1
			dst["vx"] = 0.0
			dst["vy"] = 0.0
		else:
			dst["x"] = lerpf(x0, x1, alpha)
			dst["y"] = lerpf(y0, y1, alpha)
			dst["vx"] = (x1 - x0) / dt_seg
			dst["vy"] = (y1 - y0) / dt_seg
		dst["facing"] = lerp_angle(float(a.get("f", 0.0)), float(b.get("f", 0.0)), alpha)
		var st_s: String = str(a.get("st", dst["state"]))
		dst["state"] = st_s
		dst["hp"] = float(a.get("hp", dst.get("hp", 2.0)))
		dst["recovery"] = float(a.get("rec", 0.0))
		var ct_v: float = lerpf(float(a.get("ct", 0.0)), float(b.get("ct", float(a.get("ct", 0.0)))), alpha)
		dst["chair_time"] = ct_v
		dst["chair_half_passed"] = ct_v >= float(_cur_state["config"]["chair_time"]) * 0.5
		if str(dst.get("id", "")) == "R":
			dst["sage_slow_t"] = float(a.get("ss", 0.0))
		else:
			dst["shield_t"] = float(a.get("sh", 0.0))
			dst["slash_fx_t"] = float(a.get("sl", 0.0))
			dst["slash_aim"] = float(a.get("sa", dst["facing"]))
			dst["burrowed"] = int(a.get("br", 0)) != 0
			dst["on_bastion"] = int(a.get("bs", 0)) != 0
			dst["phase_cd"] = float(a.get("ph_cd", 0.0))
			dst["oath_guard_used"] = int(a.get("ogu", 0)) != 0
			if a.has("sc"): dst["_rep_sc"] = float(a["sc"])
			if a.has("sc2"): dst["_rep_sc2"] = float(a["sc2"])
			if a.has("scd"): dst["_rep_scd"] = float(a["scd"])
		var act_s: String = str(a.get("act", ""))
		if act_s != "":
			var ap0: float = float(a.get("ap", 0.0))
			var ad_v: float = maxf(float(a.get("ad", 1.0)), 0.05)
			var ap1: float = float(b.get("ap", ad_v)) if str(b.get("act", "")) == act_s else ad_v
			var act_dict := {"type": act_s, "progress": clampf(lerpf(ap0, ap1, alpha), 0.0, ad_v), "duration": ad_v}
			if (act_s == "vault_window" or act_s == "vault_pallet") and a.has("vs") and a.has("vd"):
				var vs_a: Array = a["vs"]
				var vd_a: Array = a["vd"]
				var vr_a: Array = a.get("vr", vs_a)
				act_dict["start"] = Vector2(float(vs_a[0]), float(vs_a[1]))
				act_dict["dest"] = Vector2(float(vd_a[0]), float(vd_a[1]))
				act_dict["raw_start"] = Vector2(float(vr_a[0]), float(vr_a[1]))
			dst["action"] = act_dict
		else:
			dst["action"] = null
		if str(dst["id"]) == "R":
			dst["presence"] = float(a.get("pres", dst.get("presence", 0.0)))
			dst["presence_tier"] = int(a.get("tier", dst.get("presence_tier", 0)))
			dst["qi"] = float(a.get("qi", dst.get("qi", 2.0)))
			dst["zone_wave_cd"] = float(a.get("zw_cd", 0.0))
			dst["burst_cd"] = float(a.get("b_cd", 0.0))
			dst["dash_cd"] = float(a.get("d_cd", 0.0))
			dst["head_cd"] = float(a.get("h_cd", 0.0))
			dst["trait_cd"] = float(a.get("tr_cd", 0.0))
			if a.has("tr_id"):
				dst["trait_id"] = str(a["tr_id"])
			var cur_as: int = int(a.get("as", _last_atk_seq))
			if cur_as > _last_atk_seq and cur_as - _last_atk_seq <= 3:
				_pending_atk_fx = true
			_last_atk_seq = cur_as
		else:
			dst["gale_dash_t"] = float(a.get("gd", 0.0))
			dst["phase_dash_t"] = float(a.get("pd", 0.0))
			dst["oath_guard_t"] = float(a.get("og", 0.0))
			if st_s == "escaped":
				esc_cnt += 1
			elif st_s == "eliminated":
				elim_cnt += 1
	_cur_state["escaped"] = esc_cnt
	_cur_state["eliminated"] = elim_cnt

	# 封印石進度
	var m_list: Array = f0.get("m", [])
	var done_m := 0
	var need_t: float = float(_cur_state["config"]["machine_decode_time"])
	for mi in range(mini(m_list.size(), _cur_state["machines"].size())):
		var mv = m_list[mi]
		var mdst: Dictionary = _cur_state["machines"][mi]
		if mv is Dictionary:
			mdst["progress"] = float(mv.get("p", 0.0))
			mdst["workers"] = int(mv.get("w", 0))
			mdst["done"] = bool(mv.get("d", mdst["progress"] >= need_t - 0.1))
		else:
			mdst["progress"] = float(mv)
			mdst["workers"] = 0
			mdst["done"] = mdst["progress"] >= need_t - 0.1
		if bool(mdst["done"]):
			done_m += 1
	_cur_state["machines_done"] = done_m
	_cur_state["gates_powered"] = done_m >= int(_cur_state["config"]["machines_needed"])

	var g_list: Array = f0.get("g", [])
	for gi in range(mini(g_list.size(), _cur_state["gates"].size())):
		var gv: Dictionary = g_list[gi]
		_cur_state["gates"][gi]["open"] = bool(gv.get("open", false))
		_cur_state["gates"][gi]["progress"] = float(gv.get("p", 0.0))

	for c in _cur_state["chairs"]:
		c["occupant"] = null
	var ch_occ: Array = f0.get("ch", [])
	for co in ch_occ:
		var cid_s: String = str(co.get("id", ""))
		for c2 in _cur_state["chairs"]:
			if str(c2["id"]) == cid_s:
				c2["occupant"] = str(co.get("occ", ""))
				break

	var zw_arr: Array = []
	var zw_raw = f0.get("zw", [])
	if zw_raw is Array:
		for zw in zw_raw:
			if zw is Array and zw.size() >= 5:
				zw_arr.append({"x": float(zw[0]), "y": float(zw[1]), "radius": float(zw[2]), "tier2": int(zw[3]) != 0, "telegraph": float(zw[4])})
	_cur_state["zone_waves"] = zw_arr
	var pj_arr: Array = []
	var pj_raw = f0.get("pj", [])
	if pj_raw is Array:
		for pj in pj_raw:
			if pj is Array and pj.size() >= 5:
				var pj_r: float = float(pj[4])
				var pj_lv: int = int(pj[5]) if pj.size() >= 6 else (5 if pj_r >= 0.65 else 3)
				pj_arr.append({"x": float(pj[0]), "y": float(pj[1]), "vx": float(pj[2]), "vy": float(pj[3]), "radius": pj_r, "hit_r": pj_r, "level": pj_lv})
	_cur_state["projectiles"] = pj_arr
	var bw_arr: Array = []
	var bw_raw = f0.get("bw", [])
	if bw_raw is Array:
		for bw in bw_raw:
			if bw is Array and bw.size() >= 5:
				bw_arr.append({"x": float(bw[0]), "y": float(bw[1]), "telegraph": float(bw[2]), "telegraph_max": 0.32, "inner_r": float(bw[3]), "outer_r": float(bw[4])})
	_cur_state["burst_waves"] = bw_arr
	var chd_arr: Array = []
	var chd_raw = f0.get("chd", [])
	if chd_raw is Array:
		for hd in chd_raw:
			if hd is Array and hd.size() >= 4:
				chd_arr.append({"x": float(hd[0]), "y": float(hd[1]), "radius": float(hd[2]), "facing": float(hd[3]), "t_left": 5.0})
	_cur_state["cerberus_heads"] = chd_arr
	var stf_arr: Array = []
	var stf_raw = f0.get("stf", [])
	if stf_raw is Array:
		for sf in stf_raw:
			if sf is Array and sf.size() >= 3:
				stf_arr.append({"x": float(sf[0]), "y": float(sf[1]), "t_left": float(sf[2])})
	_cur_state["necro_staffs"] = stf_arr
	var bas_arr: Array = []
	var bas_raw = f0.get("bas", [])
	if bas_raw is Array:
		for bs in bas_raw:
			if bs is Array and bs.size() >= 3:
				bas_arr.append({"x": float(bs[0]), "y": float(bs[1]), "t_left": float(bs[2])})
	_cur_state["bastions"] = bas_arr
	var tp_arr: Array = []
	var tp_raw = f0.get("tp", [])
	if tp_raw is Array:
		for tpe in tp_raw:
			if tpe is Array and tpe.size() >= 6:
				tp_arr.append({"ox": float(tpe[0]), "oy": float(tpe[1]), "dx": float(tpe[2]), "dy": float(tpe[3]), "t_left": float(tpe[4]), "t_max": float(tpe[5])})
	_cur_state["teleports"] = tp_arr
	var bk_arr: Array = []
	var bk_raw = f0.get("bk", [])
	if bk_raw is Array:
		for bke in bk_raw:
			if bke is Array and bke.size() >= 6:
				bk_arr.append({"ox": float(bke[0]), "oy": float(bke[1]), "dx": float(bke[2]), "dy": float(bke[3]), "t_left": float(bke[4]), "t_max": float(bke[5])})
	_cur_state["blink_fx"] = bk_arr
	var st_arr: Array = []
	var st_raw = f0.get("st", [])
	if st_raw is Array:
		for ste in st_raw:
			if ste is Array and ste.size() >= 4:
				st_arr.append({"x": float(ste[0]), "y": float(ste[1]), "t_left": float(ste[2]), "t_max": float(ste[3])})
	_cur_state["stomp_fx"] = st_arr
	var fp_arr: Array = []
	var fp_raw = f0.get("fp", [])
	if fp_raw is Array:
		for fpe in fp_raw:
			if fpe is Array and fpe.size() >= 6:
				fp_arr.append({"x": float(fpe[0]), "y": float(fpe[1]), "dx": float(fpe[2]), "dy": float(fpe[3]), "mixed": int(fpe[4]) != 0, "t": t - float(fpe[5]), "life": 5.0})
	_cur_state["footprints"] = fp_arr

	for pal in _cur_state["pallets"]:
		pal["state"] = "upright"
	for ev in _events:
		if float(ev.get("time", 0.0)) > t:
			break
		var k: String = str(ev.get("kind", ""))
		if k in ["pallet_drop", "pallet_stun", "pallet_break"] and ev.has("x") and ev.has("y"):
			var ex: float = float(ev["x"])
			var ey: float = float(ev["y"])
			for pal2 in _cur_state["pallets"]:
				if absf(float(pal2["x"]) - ex) < 0.8 and absf(float(pal2["y"]) - ey) < 0.8:
					pal2["state"] = "broken" if k == "pallet_break" else "dropped"
					break

func _update_event_feed(t: float) -> void:
	if _event_label == null:
		return
	var recent: Array[String] = []
	for ev in _events:
		var et: float = float(ev.get("time", 0.0))
		if et > t:
			break
		var k: String = str(ev.get("kind", ""))
		if k == "attack_miss":
			continue
		recent.append("[%02d:%02d] %s" % [int(et) / 60, int(et) % 60, str(ev.get("text", ""))])
	var keep := recent.slice(maxi(0, recent.size() - 6), recent.size())
	_event_label.text = "\n".join(keep) if not keep.is_empty() else "對局開局佈陣中…"

func _unhandled_key_input(event: InputEvent) -> void:
	if not is_playing_view():
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var kc: int = event.keycode
		if kc == KEY_SPACE:
			get_viewport().set_input_as_handled()
			toggle_play()
		elif kc == KEY_LEFT:
			get_viewport().set_input_as_handled()
			seek_rel(-5.0)
		elif kc == KEY_RIGHT:
			get_viewport().set_input_as_handled()
			seek_rel(5.0)
		elif kc == KEY_M:
			get_viewport().set_input_as_handled()
			toggle_minimap()
		elif kc == KEY_L:
			get_viewport().set_input_as_handled()
			toggle_log()
		elif kc == KEY_H:
			get_viewport().set_input_as_handled()
			toggle_ctrl_bar()
		elif kc == KEY_0 or kc == KEY_TAB:
			get_viewport().set_input_as_handled()
			_set_cam("overview")
		elif kc == KEY_1:
			get_viewport().set_input_as_handled()
			_set_cam("R")
		elif kc == KEY_2:
			get_viewport().set_input_as_handled()
			_set_cam("S1")
		elif kc == KEY_3:
			get_viewport().set_input_as_handled()
			_set_cam("S2")
		elif kc == KEY_4:
			get_viewport().set_input_as_handled()
			_set_cam("S3")
		elif kc == KEY_5:
			get_viewport().set_input_as_handled()
			_set_cam("S4")
		elif kc == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			show_picker()
