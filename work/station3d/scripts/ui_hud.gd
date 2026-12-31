class_name UiHud
extends Control
## 對標《第五人格》對局視覺的精簡高可讀 HUD v0.2.4：
## - 對局玩家視角「不顯示小地圖」（小地圖僅保留給未來複盤／導播模式）
## - 正上方居中：剩餘密碼機數量（或大門通電）＋精簡時間與逃生／淘汰計數
## - 右上角橫排：求生與監管通用的 4 人狀態表（健康／受傷／倒地／牽起／掛椅放飛條＋50% 過半刻度線）
## - 左上角：極簡自身狀態與近期關鍵事件（不遮擋 3D 視野）
## - 正下方居中：互動大進度條（修機／開門／救人／踩板／翻越）＋情境按鍵提示

signal pause_pressed
signal shake_requested(amount: float)
signal spectate_target_clicked(actor_id: String)

class HalfLineBar extends Control:
	var ratio: float = 0.0
	var fill_color: Color = Color("f59e0b")
	var bg_color: Color = Color(0.08, 0.10, 0.14, 0.90)
	var show_half_mark: bool = true
	var half_passed: bool = false

	func _ready() -> void:
		custom_minimum_size = Vector2(76, 10)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_bar(r: float, col: Color, mark_half: bool, passed: bool) -> void:
		var nr: float = clampf(r, 0.0, 1.0)
		if absf(nr - ratio) > 0.002 or col != fill_color or mark_half != show_half_mark or passed != half_passed:
			ratio = nr
			fill_color = col
			show_half_mark = mark_half
			half_passed = passed
			queue_redraw()

	func _draw() -> void:
		var sz: Vector2 = size
		draw_rect(Rect2(Vector2.ZERO, sz), bg_color, true)
		if ratio > 0.001:
			draw_rect(Rect2(Vector2.ZERO, Vector2(sz.x * ratio, sz.y)), fill_color, true)
		draw_rect(Rect2(Vector2.ZERO, sz), Color(1.0, 1.0, 1.0, 0.28), false, 1.0)
		if show_half_mark:
			var mx: float = sz.x * 0.5
			var mark_col: Color = Color("ff4d6d") if half_passed else Color(1.0, 1.0, 1.0, 0.95)
			draw_line(Vector2(mx, 0.0), Vector2(mx, sz.y), mark_col, 2.0)

class PresenceBar extends Control:
	var value: float = 0.0
	var max_val: float = 2500.0
	var tier: int = 0

	func _ready() -> void:
		custom_minimum_size = Vector2(280, 18)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_presence(v: float, t: int) -> void:
		var nv: float = clampf(v, 0.0, max_val)
		if absf(nv - value) > 0.5 or t != tier:
			value = nv
			tier = t
			queue_redraw()

	func _draw() -> void:
		var sz: Vector2 = size
		draw_rect(Rect2(Vector2.ZERO, sz), Color(0.05, 0.07, 0.11, 0.90), true)
		var r: float = clampf(value / maxf(max_val, 1.0), 0.0, 1.0)
		var fill_col: Color = Color("38bdf8") if tier == 0 else (Color("f59e0b") if tier == 1 else Color("ff3b5c"))
		if r > 0.001:
			draw_rect(Rect2(Vector2(1.0, 1.0), Vector2((sz.x - 2.0) * r, sz.y - 2.0)), fill_col, true)
		# 一階（1000 / 2500 = 40%）醒目刻度線
		var t1_x: float = sz.x * (1000.0 / 2500.0)
		draw_line(Vector2(t1_x, 0.0), Vector2(t1_x, sz.y), Color("fef08a") if tier >= 1 else Color(1.0, 1.0, 1.0, 0.85), 2.5)
		var bd_col: Color = Color("ff4d6d") if tier >= 2 else (Color("facc15") if tier == 1 else Color(0.70, 0.85, 0.95, 0.45))
		draw_rect(Rect2(Vector2.ZERO, sz), bd_col, false, 1.5)

const Talents := preload("res://scripts/talents.gd")
const STATE_ZH := {
	"healthy": "健康",
	"injured": "受傷",
	"downed": "倒地",
	"carried": "攝縛",
	"chaired": "拘束",
	"escaped": "撤離",
	"eliminated": "封逐"
}

const ACT_ZH := {
	"decode": "解印中",
	"decoding": "解印中",
	"gate": "開陣中",
	"opening_gate": "開陣中",
	"rescue": "救援中",
	"rescuing": "救援中",
	"heal": "調息中",
	"vault_window": "跨越",
	"vault_pallet": "翻板",
	"vaulting": "翻越",
	"break_pallet": "擊碎封鎖板",
	"pickup_downed": "攝縛牽起中",
	"chair_survivor": "拘束上尖刺中",
	"plant_staff": "插下死靈法杖",
	"cast_wave": "前搖蓄勢【波動】",
	"cast_zone_wave": "前搖引導【烈波】",
	"cast_burst": "前搖蓄力【爆波】",
	"cast_teleport": "引導【虛空傳送】",
	"cerberus_lunge": "滑模飛掠突進！",
	"infuse_machine": "灌注苦行能量"
}

var _top_main: Label
var _top_sub: Label
var _hunter_card: Dictionary = {}
var _roster_cards: Array = []
var _replay_clickable: bool = false
var _watched_id: String = ""
var _left_label: Label
var _pres_box: VBoxContainer
var _pres_label: Label
var _pres_bar: PresenceBar
var _events_label: Label
var _toast_label: Label
var _toast_t: float = 0.0
var _map_box: PanelContainer
var _minimap: UiMinimap
var _events: Array[String] = []
var _show_minimap: bool = false # 對局中預設關閉，僅複盤／觀戰開啟

var _action_box: PanelContainer
var _action_label: Label
var _action_bar: HalfLineBar
var _prompt_box: PanelContainer
var _prompt_label: Label
var _skill_box: PanelContainer
var _skill_label: Label
var _wide_box: PanelContainer
var _wide_label: Label

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build()

func _build() -> void:
	# 1) 正上方居中：剩餘密碼機提示（對標第五人格正上方文字，無厚重黑框）
	var top_vb := VBoxContainer.new()
	top_vb.anchor_left = 0.5
	top_vb.anchor_right = 0.5
	top_vb.offset_left = -260
	top_vb.offset_right = 260
	top_vb.offset_top = 10
	top_vb.offset_bottom = 68
	top_vb.add_theme_constant_override("separation", 2)
	top_vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(top_vb)

	_top_main = Label.new()
	_top_main.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_top_main.add_theme_font_size_override("font_size", 21)
	_top_main.add_theme_color_override("font_color", Color("fef9c3"))
	_top_main.add_theme_color_override("font_outline_color", Color(0.03, 0.05, 0.08, 0.95))
	_top_main.add_theme_constant_override("outline_size", 6)
	top_vb.add_child(_top_main)

	_top_sub = Label.new()
	_top_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_top_sub.add_theme_font_size_override("font_size", 13)
	_top_sub.add_theme_color_override("font_color", Color("cbd5e1"))
	_top_sub.add_theme_color_override("font_outline_color", Color(0.03, 0.05, 0.08, 0.92))
	_top_sub.add_theme_constant_override("outline_size", 4)
	top_vb.add_child(_top_sub)

	# 2) 右上角橫排：裁決者頭像（僅回放／導播顯示，可點擊切視角）＋ 4 名破陣者通用狀態表（回放中皆可直接點頭像切換視角！）
	var roster_hb := HBoxContainer.new()
	roster_hb.anchor_left = 1.0
	roster_hb.anchor_right = 1.0
	roster_hb.offset_left = -576
	roster_hb.offset_right = -14
	roster_hb.offset_top = 12
	roster_hb.offset_bottom = 114
	roster_hb.alignment = BoxContainer.ALIGNMENT_END
	roster_hb.add_theme_constant_override("separation", 8)
	roster_hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(roster_hb)

	# 裁決者頭像卡（回放時顯示，點擊即切至裁決者越肩視角！）
	var h_card := PanelContainer.new()
	h_card.custom_minimum_size = Vector2(110, 98)
	h_card.add_theme_stylebox_override("panel", UiKit.stylebox(Color(0.14, 0.04, 0.06, 0.86), Color(1.0, 0.35, 0.45, 0.55), 10, 1, 7, 6))
	h_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h_card.visible = false
	h_card.gui_input.connect(_on_card_gui_input.bind("R"))
	roster_hb.add_child(h_card)
	var hcv := VBoxContainer.new()
	hcv.add_theme_constant_override("separation", 3)
	hcv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h_card.add_child(hcv)
	var h_id_lbl := Label.new()
	h_id_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	h_id_lbl.add_theme_font_size_override("font_size", 13)
	h_id_lbl.add_theme_color_override("font_color", Color("fda4af"))
	hcv.add_child(h_id_lbl)
	var h_badge := Label.new()
	h_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	h_badge.add_theme_font_size_override("font_size", 15)
	h_badge.add_theme_color_override("font_color", Color("ff4d6d"))
	hcv.add_child(h_badge)
	var h_bar := HalfLineBar.new()
	h_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hcv.add_child(h_bar)
	var h_sub := Label.new()
	h_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	h_sub.add_theme_font_size_override("font_size", 11)
	h_sub.add_theme_color_override("font_color", Color("fde047"))
	hcv.add_child(h_sub)
	_hunter_card = {"panel": h_card, "id": h_id_lbl, "badge": h_badge, "bar": h_bar, "sub": h_sub}

	_roster_cards.clear()
	for i in range(4):
		var sid_tag := "S%d" % (i + 1)
		var card := PanelContainer.new()
		card.custom_minimum_size = Vector2(104, 98)
		card.add_theme_stylebox_override("panel", UiKit.stylebox(Color(0.04, 0.06, 0.09, 0.78), Color(0.65, 0.78, 0.90, 0.25), 10, 1, 7, 6))
		card.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.gui_input.connect(_on_card_gui_input.bind(sid_tag))
		roster_hb.add_child(card)

		var cv := VBoxContainer.new()
		cv.add_theme_constant_override("separation", 3)
		cv.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(cv)

		var id_lbl := Label.new()
		id_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		id_lbl.add_theme_font_size_override("font_size", 12)
		cv.add_child(id_lbl)

		var badge_wrap := CenterContainer.new()
		badge_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cv.add_child(badge_wrap)
		var badge_icon := TextureRect.new()
		badge_icon.custom_minimum_size = Vector2(44, 44)
		badge_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		badge_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		badge_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		badge_wrap.add_child(badge_icon)

		var bar := HalfLineBar.new()
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cv.add_child(bar)

		var sub_lbl := Label.new()
		sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		sub_lbl.add_theme_font_size_override("font_size", 11)
		cv.add_child(sub_lbl)

		_roster_cards.append({
			"panel": card,
			"id": id_lbl,
			"badge_icon": badge_icon,
			"bar": bar,
			"sub": sub_lbl
		})

	# 3) 左上角極簡狀態與近期關鍵事件（半透明深底框防日光背景吃字，高度自動延展絕不截斷！）
	var left_panel := PanelContainer.new()
	left_panel.offset_left = 14
	left_panel.offset_top = 12
	left_panel.offset_right = 348
	left_panel.offset_bottom = 12
	left_panel.grow_vertical = Control.GROW_DIRECTION_END
	left_panel.add_theme_stylebox_override("panel", UiKit.stylebox(Color(0.03, 0.05, 0.08, 0.66), Color(0.55, 0.78, 0.90, 0.22), 12, 1, 12, 9))
	left_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(left_panel)

	var left_vb := VBoxContainer.new()
	left_vb.add_theme_constant_override("separation", 6)
	left_vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left_panel.add_child(left_vb)

	_left_label = Label.new()
	_left_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_left_label.add_theme_font_size_override("font_size", 14)
	_left_label.add_theme_color_override("font_color", Color("f1f5f9"))
	_left_label.add_theme_color_override("font_outline_color", Color(0.02, 0.04, 0.06, 0.92))
	_left_label.add_theme_constant_override("outline_size", 5)
	left_vb.add_child(_left_label)

	# 3.5) 左上角角色狀態欄下方：裁決者升階威壓進度條（含 1000 一階刻度線＋2500 二階滿階）
	_pres_box = VBoxContainer.new()
	_pres_box.add_theme_constant_override("separation", 3)
	_pres_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pres_box.visible = false
	left_vb.add_child(_pres_box)
	_pres_label = Label.new()
	_pres_label.add_theme_font_size_override("font_size", 13)
	_pres_label.add_theme_color_override("font_color", Color("fef08a"))
	_pres_label.add_theme_color_override("font_outline_color", Color(0.02, 0.04, 0.06, 0.95))
	_pres_label.add_theme_constant_override("outline_size", 4)
	_pres_box.add_child(_pres_label)
	_pres_bar = PresenceBar.new()
	_pres_box.add_child(_pres_bar)

	_events_label = Label.new()
	_events_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_events_label.add_theme_font_size_override("font_size", 12)
	_events_label.add_theme_color_override("font_color", Color("cbd5e1"))
	_events_label.add_theme_color_override("font_outline_color", Color(0.02, 0.04, 0.06, 0.90))
	_events_label.add_theme_constant_override("outline_size", 4)
	left_vb.add_child(_events_label)

	# 4) 小地圖容器（預設隱藏，僅供未來複盤／導播模式開啟）
	_map_box = PanelContainer.new()
	_map_box.anchor_left = 1.0
	_map_box.anchor_right = 1.0
	_map_box.offset_left = -346
	_map_box.offset_right = -14
	_map_box.offset_top = 122
	_map_box.offset_bottom = 382
	_map_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_map_box.visible = false
	add_child(_map_box)
	_minimap = UiMinimap.new()
	_map_box.add_child(_minimap)

	# 5) 正下方居中：互動讀條大進度條（對標截圖正下方進度條）
	_action_box = PanelContainer.new()
	_action_box.anchor_left = 0.5
	_action_box.anchor_right = 0.5
	_action_box.anchor_top = 1.0
	_action_box.anchor_bottom = 1.0
	_action_box.offset_left = -200
	_action_box.offset_right = 200
	_action_box.offset_top = -112
	_action_box.offset_bottom = -56
	_action_box.add_theme_stylebox_override("panel", UiKit.stylebox(Color(0.03, 0.05, 0.08, 0.72), Color(1.0, 1.0, 1.0, 0.18), 8, 1, 12, 8))
	_action_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_action_box.visible = false
	add_child(_action_box)
	var avb := VBoxContainer.new()
	avb.add_theme_constant_override("separation", 5)
	avb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_action_box.add_child(avb)
	_action_label = Label.new()
	_action_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_action_label.add_theme_font_size_override("font_size", 15)
	avb.add_child(_action_label)
	_action_bar = HalfLineBar.new()
	_action_bar.custom_minimum_size = Vector2(360, 13)
	avb.add_child(_action_bar)

	# 6) 底部情境按鍵提示
	_prompt_box = PanelContainer.new()
	_prompt_box.anchor_left = 0.5
	_prompt_box.anchor_right = 0.5
	_prompt_box.anchor_top = 1.0
	_prompt_box.anchor_bottom = 1.0
	_prompt_box.offset_left = -220
	_prompt_box.offset_right = 220
	_prompt_box.offset_top = -48
	_prompt_box.offset_bottom = -14
	_prompt_box.add_theme_stylebox_override("panel", UiKit.stylebox(Color(0.03, 0.05, 0.08, 0.68), Color(0.98, 0.88, 0.45, 0.35), 8, 1, 10, 5))
	_prompt_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompt_box.visible = false
	add_child(_prompt_box)
	_prompt_label = Label.new()
	_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_prompt_label.add_theme_font_size_override("font_size", 15)
	_prompt_label.add_theme_color_override("font_color", Color("fef08a"))
	_prompt_box.add_child(_prompt_label)

	# 7) 中央上方事件吐司（過半／震懾／通電／淘汰；與烈波橫幅完全錯開零重疊）
	_toast_label = Label.new()
	_toast_label.anchor_left = 0.5
	_toast_label.anchor_right = 0.5
	_toast_label.anchor_top = 0.0
	_toast_label.anchor_bottom = 0.0
	_toast_label.offset_left = -360
	_toast_label.offset_right = 360
	_toast_label.offset_top = 148
	_toast_label.offset_bottom = 186
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.add_theme_font_size_override("font_size", 22)
	_toast_label.add_theme_color_override("font_color", Color("fff7ed"))
	_toast_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_toast_label.add_theme_constant_override("outline_size", 6)
	_toast_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_toast_label)

	# 8) 右下角技能與威壓／資源面板（自動向上延展高度，5～6 行完整技能說明永不裁切！）
	_skill_box = PanelContainer.new()
	_skill_box.anchor_left = 1.0
	_skill_box.anchor_right = 1.0
	_skill_box.anchor_top = 1.0
	_skill_box.anchor_bottom = 1.0
	_skill_box.offset_left = -384
	_skill_box.offset_right = -16
	_skill_box.offset_top = -176
	_skill_box.offset_bottom = -16
	_skill_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_skill_box.add_theme_stylebox_override("panel", UiKit.stylebox(Color(0.03, 0.055, 0.085, 0.84), Color(0.42, 0.85, 0.94, 0.38), 12, 1, 14, 10))
	_skill_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_skill_box)
	_skill_label = Label.new()
	_skill_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_skill_label.add_theme_font_size_override("font_size", 13)
	_skill_label.add_theme_color_override("font_color", Color("f1f5f9"))
	_skill_box.add_child(_skill_label)

	# 9) 烈波全景選目標提示橫幅（固定在正上方計分板正下方 72..140px，與吐司零重疊）
	_wide_box = PanelContainer.new()
	_wide_box.anchor_left = 0.5
	_wide_box.anchor_right = 0.5
	_wide_box.anchor_top = 0.0
	_wide_box.anchor_bottom = 0.0
	_wide_box.offset_left = -410
	_wide_box.offset_right = 410
	_wide_box.offset_top = 72
	_wide_box.offset_bottom = 140
	_wide_box.add_theme_stylebox_override("panel", UiKit.stylebox(Color(0.04, 0.08, 0.14, 0.92), Color("facc15"), 12, 2, 16, 8))
	_wide_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wide_box.visible = false
	add_child(_wide_box)
	_wide_label = Label.new()
	_wide_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_wide_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_wide_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_wide_label.add_theme_font_size_override("font_size", 15)
	_wide_label.add_theme_color_override("font_color", Color("fef08a"))
	_wide_box.add_child(_wide_label)

func set_wide_aim_overlay(active: bool, text: String = "") -> void:
	if _wide_box == null:
		return
	_wide_box.visible = active
	if active and _wide_label != null:
		_wide_label.text = text

func bind_world(w: World) -> void:
	if _minimap != null:
		_minimap.bind(w)

func set_replay_minimap_visible(v: bool) -> void:
	_show_minimap = v
	if _map_box != null:
		_map_box.visible = v

func set_replay_interactive(active: bool, watched_id: String = "") -> void:
	_replay_clickable = active
	_watched_id = watched_id
	var mf := Control.MOUSE_FILTER_STOP if active else Control.MOUSE_FILTER_IGNORE
	var cur := Control.CURSOR_POINTING_HAND if active else Control.CURSOR_ARROW
	if not _hunter_card.is_empty():
		var hp: PanelContainer = _hunter_card["panel"]
		hp.visible = active
		hp.mouse_filter = mf
		hp.mouse_default_cursor_shape = cur
	for rc in _roster_cards:
		var cp: PanelContainer = rc["panel"]
		cp.mouse_filter = mf
		cp.mouse_default_cursor_shape = cur
	# 回放模式中將右下角技能欄自動上移避開底部播放控制條，零重疊！
	if _skill_box != null:
		_skill_box.offset_bottom = -126 if active else -16
		_skill_box.offset_top = -286 if active else -176

func _on_card_gui_input(event: InputEvent, actor_id: String) -> void:
	if not _replay_clickable:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		spectate_target_clicked.emit(actor_id)

func reset_round() -> void:
	_events.clear()
	if _events_label != null:
		_events_label.text = ""
	_toast_t = 0.0
	if _toast_label != null:
		_toast_label.text = ""
	if _action_box != null:
		_action_box.visible = false
	if _prompt_box != null:
		_prompt_box.visible = false
	if _wide_box != null:
		_wide_box.visible = false
	if _pres_box != null:
		_pres_box.visible = false
	if _map_box != null:
		_map_box.visible = _show_minimap

func push_event(txt: String, is_toast: bool = false) -> void:
	_events.push_front(txt)
	if _events.size() > 4:
		_events.pop_back()
	if _events_label != null:
		_events_label.text = "\n".join(_events)
	if is_toast and _toast_label != null:
		_toast_label.text = txt
		_toast_t = 3.0

func trigger_shake(amt: float) -> void:
	shake_requested.emit(amt)

func _process(delta: float) -> void:
	if _toast_t > 0.0:
		_toast_t -= delta
		if _toast_t <= 0.0 and _toast_label != null:
			_toast_label.text = ""

func update_hud(state: Dictionary, side: String, human_id: String, obs: Dictionary) -> void:
	if state.is_empty():
		return
	if _show_minimap and _minimap != null:
		_minimap.update_data(state, side, human_id, obs)

	# 1) 正上方：剩餘密碼機數／通電狀態
	var t_left: float = maxf(0.0, float(state["time_limit"]) - float(state["time"]))
	var mm: int = int(t_left) / 60
	var ss: int = int(t_left) % 60
	var md: int = int(state["machines_done"])
	var mn: int = int(state["config"]["machines_needed"])
	var rem_m: int = maxi(0, mn - md)
	var gates_open: int = 0
	for g in state["gates"]:
		if bool(g["open"]):
			gates_open += 1
	if bool(state["gates_powered"]):
		_top_main.text = "傳送陣已激活！（已開啟 %d/2）" % gates_open
		_top_main.add_theme_color_override("font_color", Color("6ee7b7"))
	else:
		_top_main.text = "%d 座封印石尚未解封" % rem_m
		_top_main.add_theme_color_override("font_color", Color("fef9c3"))
	var h_st_top: String = str(state.get("hatch", {}).get("state", "hidden"))
	var h_txt := "★裂隙敞開" if h_st_top == "open" else ("裂隙已顯現" if h_st_top == "closed" else "裂隙未顯現")
	_top_sub.text = "%02d:%02d  ·  %s  ·  撤離 %d  ·  封逐 %d" % [mm, ss, h_txt, int(state["escaped"]), int(state["eliminated"])]

	# 2) 右上角橫排：裁決者頭像（回放可點）＋ 4 人通用狀態表（含 50% 過半血線條，回放可點頭像切視角！）
	if _replay_clickable and not _hunter_card.is_empty():
		var reg_h := StationRules.regulator_of(state)
		var hp_p: PanelContainer = _hunter_card["panel"]
		var h_id: Label = _hunter_card["id"]
		var h_bd: Label = _hunter_card["badge"]
		var h_br: HalfLineBar = _hunter_card["bar"]
		var h_sb: Label = _hunter_card["sub"]
		var h_watch: bool = (_watched_id == "R")
		var pres_h: float = float(reg_h.get("presence", 0.0))
		var tier_h: int = int(reg_h.get("presence_tier", 0))
		h_id.text = "☠ %s" % str(reg_h.get("char_name", "裁決者"))
		h_bd.text = "👁 視角中" if h_watch else ("二階" if tier_h >= 2 else ("一階" if tier_h == 1 else "零階"))
		h_br.set_bar(clampf(pres_h / 2500.0, 0.0, 1.0), Color("ff4d6d") if tier_h >= 2 else Color("f59e0b"), false, false)
		h_sb.text = "點此切全景" if h_watch else "點頭像看視角"
		hp_p.add_theme_stylebox_override("panel", UiKit.stylebox(
			Color(0.24, 0.06, 0.10, 0.92) if h_watch else Color(0.12, 0.04, 0.06, 0.82),
			Color("facc15") if h_watch else Color(1.0, 0.35, 0.45, 0.50),
			10, 2 if h_watch else 1, 7, 6
		))

	var roster: Array = obs.get("roster", [])
	if roster.is_empty():
		roster = StationRules.build_roster_info(state, side != "regulator")
	for i in range(mini(4, roster.size())):
		var info: Dictionary = roster[i]
		var card: Dictionary = _roster_cards[i]
		var panel: PanelContainer = card["panel"]
		var id_lbl: Label = card["id"]
		var bar: HalfLineBar = card["bar"]
		var sub_lbl: Label = card["sub"]

		var sid: String = str(info["id"])
		var cname: String = str(info.get("char_name", ""))
		var hp_val: float = float(info.get("hp", 2.0))
		var st_s: String = str(info["state"])
		var is_me: bool = (sid == human_id) or (_replay_clickable and sid == _watched_id)
		var ctime: float = float(info.get("chair_time", 0.0))
		var cmax: float = maxf(float(info.get("chair_max", 60.0)), 1.0)
		var ccnt: int = int(info.get("chair_count", 0))
		var half_p: bool = bool(info.get("chair_half_passed", false))
		var bleed: float = float(info.get("bleedout", 240.0))
		var bmax: float = maxf(float(info.get("bleedout_max", 240.0)), 1.0)
		var act_s: String = str(info.get("activity", ""))

		id_lbl.text = "%s·%s%s" % [sid, cname.substr(0, 2) if cname != "" else "", "★" if is_me else ""]
		id_lbl.add_theme_color_override("font_color", Color("67e8f9") if is_me else Color("e2e8f0"))

		var st_zh: String = str(STATE_ZH.get(st_s, st_s))
		var st_col: Color = Color("4ade80")
		var border_col: Color = Color(0.60, 0.78, 0.90, 0.28)
		if st_s == "injured":
			st_col = Color("fde047")
			border_col = Color(0.95, 0.82, 0.25, 0.55)
		elif st_s == "downed":
			st_col = Color("fb923c")
			border_col = Color(0.98, 0.52, 0.20, 0.75)
		elif st_s == "carried":
			st_col = Color("c084fc")
			border_col = Color(0.75, 0.45, 0.98, 0.75)
		elif st_s == "chaired":
			st_col = Color("ff4d6d")
			border_col = Color(1.0, 0.25, 0.35, 0.92)
		elif st_s == "escaped":
			st_col = Color("34d399")
			border_col = Color(0.20, 0.82, 0.55, 0.65)
		elif st_s == "eliminated":
			st_col = Color("94a3b8")
			border_col = Color(0.45, 0.50, 0.58, 0.35)
		if is_me:
			border_col = Color(0.35, 0.88, 0.98, 0.85)
		panel.add_theme_stylebox_override("panel", UiKit.stylebox(Color(0.04, 0.06, 0.09, 0.78), border_col, 10, 2 if (is_me or st_s == "chaired") else 1, 7, 6))

		var badge_icon: TextureRect = card["badge_icon"]
		var og_active: bool = float(info.get("oath_guard_t", 0.0)) > 0.1
		badge_icon.texture = UiKit.status_medallion(st_s, hp_val, clampf(ctime / cmax, 0.0, 1.0), og_active, bool(info.get("burrowed", false)), bool(info.get("on_bastion", false)))

		var ratio: float = clampf(ctime / cmax, 0.0, 1.0)
		var bar_col: Color = Color("ef4444") if half_p else Color("f59e0b")
		var show_half: bool = true
		var sub_txt: String = "未拘束"
		var sub_col: Color = Color("94a3b8")

		if st_s == "eliminated":
			ratio = 1.0
			bar_col = Color("64748b")
			sub_txt = "已封逐"
		elif st_s == "escaped":
			ratio = 1.0
			bar_col = Color("10b981")
			show_half = false
			sub_txt = "已撤離"
			sub_col = Color("34d399")
		elif st_s == "chaired":
			var left_s: int = maxi(0, int(ceil(cmax - ctime)))
			sub_txt = ("%s %ds" % ["半封!" if half_p else "未過半", left_s])
			sub_col = Color("ff4d6d") if half_p else Color("fde047")
		elif st_s == "downed":
			if ctime <= 0.1:
				ratio = clampf(1.0 - bleed / bmax, 0.0, 1.0)
				bar_col = Color("ea580c")
				show_half = false
			sub_txt = "力竭 %ds" % maxi(0, int(ceil(bleed)))
			sub_col = Color("fb923c")
		elif ccnt > 0:
			sub_txt = "已過半!再拘封" if half_p else ("未過半 %d%%" % int(round(ratio * 100.0)))
			sub_col = Color("f87171") if half_p else Color("fbbf24")
		elif side != "regulator" and act_s != "" and act_s != "idle" and act_s != "moving":
			sub_txt = str(ACT_ZH.get(act_s, ""))
			sub_col = Color("7dd3fc")

		bar.set_bar(ratio, bar_col, show_half, half_p)
		sub_lbl.text = sub_txt
		sub_lbl.add_theme_color_override("font_color", sub_col)

	# 3) 左上角極簡自身狀態（不含小地圖，不遮視野）
	var lines: Array[String] = []
	if side == "spectator":
		var reg_sp := StationRules.regulator_of(state)
		lines.append("🎬 3D 導播觀戰｜%s vs 4 破陣者" % str(reg_sp.get("char_name", "裁決者")))
		lines.append("空白鍵 暫停/播放・←/→ 快進 5s・M 戰術小地圖")
		if _pres_box != null:
			_pres_box.visible = true
			var pv_s: float = float(reg_sp.get("presence", 0.0))
			var pt_s: int = int(reg_sp.get("presence_tier", 0))
			var tnames_s: Array[String] = ["零階", "一階解鎖", "二階質變！"]
			_pres_label.text = "裁決者威壓：%d / 2500 ｜ %s" % [int(round(pv_s)), tnames_s[clampi(pt_s, 0, 2)]]
			_pres_bar.set_presence(pv_s, pt_s)
	elif side == "regulator":
		var reg := StationRules.regulator_of(state)
		if float(reg["stun_t"]) > 0.0:
			lines.append("【封鎖板震退 %.1fs】" % float(reg["stun_t"]))
		elif float(reg["recovery"]) > 0.0:
			lines.append("【收勢硬直 %.1fs】" % float(reg["recovery"]))
		elif reg["carrying_id"] != null:
			lines.append("【攝縛 %s】靠近封印尖刺按 E 拘束" % str(reg["carrying_id"]))
		else:
			lines.append("裁決者｜左鍵攻擊・E 攝縛/拘束/擊碎封鎖板/跨越")
		var vis_arr: Array = obs.get("visible", [])
		var sil_arr: Array = obs.get("silhouettes", [])
		lines.append("視線：直視 %d｜氣機輪廓 %d｜封印石修時才晃" % [vis_arr.size(), sil_arr.size()])
		var fp_arr: Array = obs.get("footprints", [])
		var fp_clean := 0
		var fp_mixed := 0
		for fp in fp_arr:
			if bool(fp.get("mixed", false)):
				fp_mixed += 1
			else:
				fp_clean += 1
		lines.append("足跡：青(單人) %d｜琥珀(混雜) %d" % [fp_clean, fp_mixed])
		if _pres_box != null:
			_pres_box.visible = true
			var pv: float = float(reg.get("presence", 0.0))
			var pt: int = int(reg.get("presence_tier", 0))
			var tnames: Array[String] = ["零階（0/1000）", "一階已解鎖（烈波/合獵）", "二階質變！（滿階 Lv.5）"]
			_pres_label.text = "威壓升階：%d / 2500 ｜ %s" % [int(round(pv)), tnames[clampi(pt, 0, 2)]]
			_pres_bar.set_presence(pv, pt)
	else:
		if _pres_box != null:
			_pres_box.visible = false
		var rinfo: Dictionary = obs.get("regulator", {})
		var rtier: String = str(rinfo.get("tier", "none"))
		if rtier == "clear":
			var dd_hb := float(rinfo.get("dist", 99.0))
			var lv_hb := "♥♥♥ 極危！" if dd_hb < 4.5 else ("♥♥ 紅光接近" if dd_hb < 8.0 else "♥ 視線警戒")
			lines.append("⚠ %s｜裁決者距離 %.1f 格" % [lv_hb, dd_hb])
		elif rtier == "heartbeat":
			var band_map := {"close": "♥♥♥ 極近！", "mid": "♥♥ 接近中", "edge": "♥ 外緣"}
			var btxt: String = str(band_map.get(str(rinfo.get("dist_band", "mid")), "接近中"))
			lines.append("心跳警戒：%s（越近越大聲/越紅）" % btxt)
		else:
			lines.append("破陣者｜停下按住 E 解印/救援/調息/放封鎖板・移動+E 跨越")
	_left_label.text = "\n".join(lines)

	# 4) 正下方互動進度條與情境按鍵提示 + 右下角技能威壓條
	_update_action_and_prompt(state, side, human_id)
	_update_skill_panel(state, side, human_id)

func _update_skill_panel(state: Dictionary, side: String, human_id: String) -> void:
	if _skill_label == null:
		return
	var me := StationRules.get_player(state, human_id)
	if me.is_empty():
		_skill_box.visible = false
		return
	_skill_box.visible = true
	var cid: String = str(me.get("char_id", ""))
	var slines: Array[String] = []
	if side == "regulator":
		var pres: int = int(round(float(me.get("presence", 0.0))))
		var tier: int = int(me.get("presence_tier", 0))
		var tier_names: Array[String] = ["零階", "一階", "二階(滿)"]
		var tier_txt: String = tier_names[clampi(tier, 0, 2)]
		slines.append("【%s】威壓 %d/2500（%s）" % [str(me.get("char_name", "裁決者")), pres, tier_txt])
		var tr_cd: float = float(me.get("trait_cd", 0.0))
		var tr_nm: String = str(me.get("trait_name", "瞬閃"))
		slines.append("[V] 特質·%s：%s" % [tr_nm, "就緒" if tr_cd <= 0.0 else "%.0fs" % ceilf(tr_cd)])
		if cid == "wave_warden":
			var w_lv_txt := "Lv.5 (12格巨波)" if tier >= 2 else "Lv.3 (4.2格細波)"
			slines.append("氣功槽：%.1f / %.0f｜波動：%s" % [float(me.get("qi", 0.0)), float(me.get("qi_max", 2.0)), w_lv_txt])
			slines.append("[Q] 波動(1氣・吃前後搖)：%s" % ("就緒" if float(me.get("wave_cd", 0.0)) <= 0.0 and float(me.get("qi", 0.0)) >= 1.0 else "%.1fs" % float(me.get("wave_cd", 0.0))))
			slines.append("[R] 全圖自由烈波%s：%s" % ["(二階回退)" if tier >= 2 else "", "一階解鎖" if tier < 1 else ("按R開廣角自由選點" if float(me.get("zone_wave_cd", 0.0)) <= 0.0 else "%.1fs" % float(me.get("zone_wave_cd", 0.0)))])
			slines.append("[F] 爆波(2氣)：%s" % ("二階解鎖" if tier < 2 else ("就緒" if float(me.get("burst_cd", 0.0)) <= 0.0 and float(me.get("qi", 0.0)) >= 2.0 else "%.1fs" % float(me.get("burst_cd", 0.0)))))
		elif cid == "cerberus":
			var mk_need: float = 1.35 if tier >= 2 else 2.15
			var mk_p: float = float(me.get("mark_progress", 0.0))
			var mk_pct: int = int(round(clampf(mk_p / mk_need, 0.0, 1.0) * 100.0))
			var head_on: bool = not state.get("cerberus_heads", []).is_empty()
			var reach_zh := "4身位" if tier >= 2 else "3身位"
			slines.append("常態普攻 1.5 傷｜凝視充能(%s)→滑模突進(%s・小後搖)" % ["%.2fs" % mk_need, reach_zh])
			slines.append("[Q] 滑模飛掠(0.5)：%s" % ("★滿層鎖定! 按Q突進" if mk_p >= mk_need and float(me.get("dash_cd", 0.0)) <= 0.0 else ("凝視充能 %d%%" % mk_pct if me.get("mark_target", null) != null else ("凝視中(望向目標)" if float(me.get("dash_cd", 0.0)) <= 0.0 else "冷卻 %.1fs" % float(me.get("dash_cd", 0.0))))))
			slines.append("[R] %s：%s" % ["前撲撕咬(0.5)" if head_on else "合獵放頭(踏入自動咬0.5)", "一階解鎖" if tier < 1 else ("可發動!" if head_on else ("就緒" if float(me.get("head_cd", 0.0)) <= 0.0 else "%.1fs" % float(me.get("head_cd", 0.0))))])
			slines.append("[F] 雙首同噬(1.0)：%s" % ("可發動!" if head_on else "需先放頭"))
	else:
		var hp_s: float = float(me.get("hp", 2.0))
		slines.append("【%s】血量 %.1f / 2.0" % [str(me.get("char_name", "破陣者")), hp_s])
		if cid == "revenant":
			var sr_pct: int = int(round(float(me.get("self_revive_prog", 0.0)) / 20.0 * 100.0))
			slines.append("存在感×0.5・受治2×・自癒層數 %d/5" % mini(int(me.get("self_revive_stacks", 0)), 5))
			slines.append("[Q] 埋地(剩%d)：%s" % [int(me.get("burrow_charges", 0)), ("埋地中 %.0fs" % float(me.get("burrow_t", 0.0))) if bool(me.get("burrowed", false)) else ("倒地可用" if float(me.get("burrow_cd", 0.0)) <= 0.0 else "%.1fs" % float(me.get("burrow_cd", 0.0)))])
			slines.append("[R] 死靈法杖(剩%d)：%s" % [int(me.get("staff_charges", 0)), "就緒(距尖刺3.5~9格)" if float(me.get("staff_cd", 0.0)) <= 0.0 else "%.1fs" % float(me.get("staff_cd", 0.0))])
			if str(me["state"]) == "downed" and not bool(me.get("burrowed", false)):
				slines.append("自動倒地自癒中：%d%%" % sr_pct)
		elif cid == "rockwall_guardian":
			slines.append("[Q] 踐踏(%.1f/2層)：%s" % [float(me.get("stomp_charges", 0.0)), "就緒" if float(me.get("stomp_charges", 0.0)) >= 1.0 and float(me.get("stomp_min_cd", 0.0)) <= 0.0 else "%.1fs" % float(me.get("stomp_min_cd", 0.0))])
			slines.append("[R] 土堡：%s" % ("土堡上(按R提前落地)" if bool(me.get("on_bastion", false)) else ("就緒" if float(me.get("bastion_cd", 0.0)) <= 0.0 else "%.1fs" % float(me.get("bastion_cd", 0.0)))))
		elif cid == "knight":
			slines.append("精力條：%.1f / 3.0" % float(me.get("stamina", 0.0)))
			slines.append("[Q] 盾檔(1精)：%s" % ("舉盾中!" if float(me.get("shield_t", 0.0)) > 0.0 else ("就緒" if float(me.get("shield_cd", 0.0)) <= 0.0 and float(me.get("stamina", 0.0)) >= 1.0 else "%.1fs" % float(me.get("shield_cd", 0.0)))))
			slines.append("[R] 劍擊(1精)：%s" % ("就緒" if float(me.get("slash_cd", 0.0)) <= 0.0 and float(me.get("stamina", 0.0)) >= 1.0 else "%.1fs" % float(me.get("slash_cd", 0.0))))
		elif cid == "gale_feather":
			var gc: int = int(me.get("gale_charges", 0))
			var dash_t: float = float(me.get("gale_dash_t", 0.0))
			var land_t: float = float(me.get("gale_land_t", 0.0))
			slines.append("旋風突進固定 %d/3 層（不再生）｜解印 90%%" % gc)
			var g_state := ""
			if dash_t > 0.0:
				g_state = "突進中(無敵 %.2fs)!" % dash_t
			elif land_t > 0.0:
				g_state = "落地收勢 %.2fs" % land_t
			elif float(me.get("gale_cd", 0.0)) > 0.0:
				g_state = "段間冷卻 %.1fs" % float(me.get("gale_cd", 0.0))
			elif gc > 0:
				g_state = "就緒(朝面向/移動方向4.5格)"
			else:
				g_state = "已耗盡"
			slines.append("[Q] 旋風突進(0.33s全程無敵)：%s" % g_state)
		elif cid == "sage":
			var sc: int = int(me.get("sage_charges", 0))
			var chg_pct: int = int(round(clampf(float(me.get("sage_charge_t", 0.0)) / 20.0, 0.0, 1.0) * 100.0))
			slines.append("律動充能 %d/2（下一層 %d%%）｜解印 100%%・翻越-12%%・受擊加速1.5s" % [sc, chg_pct if sc < 2 else 100])
			var cast_cd: float = float(me.get("sage_cast_cd", 0.0))
			var cast_ready: bool = sc >= 1 and cast_cd <= 0.0
			var cast_txt: String = "就緒" if cast_ready else ("間隔 %.1fs" % cast_cd if cast_cd > 0.0 else "充能不足")
			if float(me.get("sage_self_t", 0.0)) > 0.0:
				slines.append("[Q] 自修律動：生效中 %.1fs（解印 130%%）" % float(me.get("sage_self_t", 0.0)))
			else:
				slines.append("[Q] 自修律動(15s解印130%%)：%s" % cast_txt)
			slines.append("[R] 傳導減CD(-35%%/上限8s/地板3s)：%s" % ("就緒(自動選最佳隊友)" if cast_ready else cast_txt))
		elif cid == "ascetic":
			var stks: int = int(me.get("ascetic_stacks", 0))
			slines.append("越修越快 %d/4 層（%d%%）｜苦行條 %.1f/3.0" % [stks, 95 + stks * 10, float(me.get("ascetic_bars", 0.0))])
			slines.append("[Q] 苦行灌注(+20%%)：%s" % ("就緒(需貼近封印石)" if float(me.get("ascetic_bars", 0.0)) >= 1.0 and float(me.get("ascetic_infuse_cd", 0.0)) <= 0.0 else ("%.1fs" % float(me.get("ascetic_infuse_cd", 0.0)) if float(me.get("ascetic_infuse_cd", 0.0)) > 0.0 else "需滿1條")))
			slines.append("[R] 傳遞苦行條(3格內)：%s" % ("就緒(倒地可用)" if float(me.get("ascetic_bars", 0.0)) >= 1.0 and float(me.get("ascetic_transfer_cd", 0.0)) <= 0.0 else "需滿1條/冷卻中"))
		else:
			slines.append("標準 100% 解印速度（無技能減益・預設保底角）")
		var tp_lbl: String = str(me.get("talent_preset", "39"))
		var t_extra: Array[String] = []
		if Talents.has_major(me, "phase_step"):
			var pcd: float = float(me.get("phase_cd", 0.0))
			t_extra.append("[C]殘影:" + ("就緒" if pcd <= 0.0 else "%.0fs" % ceilf(pcd)))
		if float(me.get("oath_guard_t", 0.0)) > 0.0:
			t_extra.append("誓約護盾 %.0fs" % ceilf(float(me.get("oath_guard_t", 0.0))))
		slines.append("天賦 %s%s" % [tp_lbl, ("｜" + "・".join(t_extra)) if not t_extra.is_empty() else ""])
		if int(me.get("ascetic_gifted_bars", 0)) > 0:
			slines.append("[F] 受贈苦行條(%d條)：貼近封印石灌注 +12%%" % int(me.get("ascetic_gifted_bars", 0)))
	_skill_label.text = "\n".join(slines)

func _update_action_and_prompt(state: Dictionary, side: String, human_id: String) -> void:
	var me := StationRules.get_player(state, human_id)
	if me.is_empty():
		_action_box.visible = false
		_prompt_box.visible = false
		return

	if me.get("action", null) != null:
		var act: Dictionary = me["action"]
		var atype: String = str(act.get("type", ""))
		var prog: float = float(act.get("progress", 0.0))
		var dur: float = maxf(float(act.get("duration", 1.0)), 0.01)
		var pct: float = clampf(prog / dur, 0.0, 1.0)
		var label_t: String = str(ACT_ZH.get(atype, atype))
		var tid: String = str(act.get("target_id", ""))
		var coop_note := ""
		var bar_col: Color = Color("f43f5e") if atype.begins_with("cast_") else (Color("38bdf8") if atype == "decode" else (Color("10b981") if atype == "gate" else Color("facc15")))
		if atype == "decode":
			for m_hud in state.get("machines", []):
				if str(m_hud["id"]) == tid:
					var w_cnt: int = int(m_hud.get("workers", 1))
					if w_cnt >= 2:
						var mul_tbl := [0.0, 1.0, 1.33, 1.65, 1.95]
						var each_pct: int = int(round((float(mul_tbl[mini(w_cnt, 4)]) / float(w_cnt)) * 100.0))
						coop_note = "  【合修減速：%d人・每人%d%%】" % [w_cnt, each_pct]
						bar_col = Color("f59e0b")
					break
		_action_label.text = "%s %s   %d%%%s" % [label_t, tid, int(round(pct * 100.0)), coop_note]
		_action_bar.set_bar(pct, bar_col, false, false)
		_action_box.visible = true
	elif side == "regulator" and (float(me.get("recovery", 0.0)) > 0.02 or float(me.get("stun_t", 0.0)) > 0.02):
		var st_t: float = float(me.get("stun_t", 0.0))
		var rec_t: float = float(me.get("recovery", 0.0))
		var rec_max: float = maxf(float(me.get("recovery_max", 1.0)), maxf(rec_t, 0.5))
		if st_t > 0.02:
			_action_label.text = "【震暈硬直・無法行動】 %.1fs" % st_t
			_action_bar.set_bar(clampf(st_t / 3.5, 0.0, 1.0), Color("f59e0b"), false, false)
		else:
			_action_label.text = "【後搖／收勢硬直・無法移動】 %.2fs" % rec_t
			_action_bar.set_bar(clampf(rec_t / rec_max, 0.0, 1.0), Color("ef4444"), false, false)
		_action_box.visible = true
	else:
		_action_box.visible = false

	var prompt: String = ""
	if side == "regulator":
		if me["carrying_id"] != null:
			var ch_e = StationRules.find_chair_near(state, me, false)
			if ch_e != null:
				prompt = "[按 E] 將 %s 拘束於封印尖刺" % str(me["carrying_id"])
			else:
				prompt = "攝縛 %s 中 — 前往附近封印尖刺拘束" % str(me["carrying_id"])
		elif float(me.get("recovery", 0.0)) <= 0.0 and me.get("action", null) == null:
			var down_near: String = ""
			for s in StationRules.survivor_list(state):
				if s["state"] == "downed" and Vector2(float(me["x"]), float(me["y"])).distance_to(Vector2(float(s["x"]), float(s["y"]))) <= 1.75:
					down_near = str(s["name"])
					break
			if down_near != "":
				prompt = "[按 E] 攝縛倒地的 %s" % down_near
			elif StationRules.find_pallet_near(state, me, "dropped") != null:
				prompt = "[按 E] 擊碎封鎖板（2.0s）"
			elif StationRules.find_window_near(state, me) != null:
				prompt = "[按 E] 翻越跨越口（1.6s）"
	else:
		var st_m: String = str(me.get("state", ""))
		if st_m == "chaired":
			var left_c: int = maxi(0, int(ceil(float(state["config"]["chair_time"]) - float(me.get("chair_time", 0.0)))))
			var half_txt: String = "【已過半封線】" if bool(me.get("chair_half_passed", false)) else "【未過半】"
			prompt = "拘束於封印尖刺 %s 剩餘 %d 秒 — 等待隊友救援" % [half_txt, left_c]
		elif st_m == "downed":
			prompt = "倒地狀態 — 等待隊友調息扶起"
		elif st_m == "carried":
			prompt = "已被裁決者攝縛押送..."
		elif st_m in ["healthy", "injured"] and me.get("action", null) == null:
			var occ_c = StationRules.find_chair_near(state, me, true)
			if occ_c != null:
				prompt = "[停下按住 E] 救下封印尖刺上的隊友（1.2s）"
			elif StationRules.find_pallet_near(state, me, "upright") != null:
				prompt = "[停下按 E] 放下封鎖板（可震退裁決者）"
			elif StationRules.find_heal_target_near(state, me) != null:
				var ht: Dictionary = StationRules.find_heal_target_near(state, me)
				var hpct: int = int(round(float(ht.get("heal_progress", 0.0)) / maxf(float(state["config"]["heal_time"]), 1.0) * 100.0))
				prompt = "[停下按住 E] %s %s（%d%%）" % ["扶起倒地" if ht["state"] == "downed" else "調息", str(ht["name"]), hpct]
			elif StationRules.find_pallet_near(state, me, "dropped") != null:
				prompt = "[移動中按 E] 翻越封鎖板"
			elif StationRules.find_window_near(state, me) != null:
				prompt = "[移動中按 E] 翻越跨越口"
			else:
				var gate_n = StationRules.find_gate_near(state, me)
				if gate_n != null:
					if bool(gate_n["open"]):
						prompt = "傳送陣已開啟！直接走進陣眼中央撤離"
					else:
						var gp: int = int(round(float(gate_n["progress"]) / maxf(float(state["config"]["gate_open_time"]), 1.0) * 100.0))
						prompt = "[停下按住 E] 充能開啟 %s（%d%%）" % [str(gate_n["label"]), gp]
				else:
					var mach_n = StationRules.find_machine_near(state, me)
					if mach_n != null and not bool(state["gates_powered"]):
						var mp: int = int(round(float(mach_n["progress"]) / maxf(float(state["config"]["machine_decode_time"]), 1.0) * 100.0))
						prompt = "[停下按住 E] 解封 %s（%d%%）" % [str(mach_n["id"]), mp]

	_prompt_box.visible = prompt != ""
	_prompt_label.text = prompt
