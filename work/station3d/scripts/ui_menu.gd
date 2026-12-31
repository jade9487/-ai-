class_name UiMenu
extends Control
## 主選單：3D 站景環繞展示當背景，左側玻璃面板選陣營／角色／對局設定。
## 標題列固定在面板上方、開始與回放按鈕釘在面板底部（捲動區只放設定，1600×900 免捲動），
## 操作速查收進右上「？操作說明」覆蓋層。

signal start_pressed(side: String, difficulty: String, seed_val: int, hunter_role: String, surv_roles: Array, use_deploy_ui: bool, bo1: bool)
signal replay_pressed

const Roles := preload("res://scripts/roles.gd")

const BG_SHADER := """
shader_type canvas_item;
void fragment() {
	float left = smoothstep(0.66, 0.20, UV.x);
	float bottom = smoothstep(0.80, 1.0, UV.y) * 0.45;
	float top = smoothstep(0.10, 0.0, UV.y) * 0.45;
	float a = clamp(left * 0.88 + bottom * 0.45 + top * 0.5, 0.0, 0.93);
	COLOR = vec4(0.006, 0.017, 0.030, a);
}
"""

const DIFF_INFO := {
	"easy": "休閒：Bot 裁決者追擊節奏較緩；隊友較積極。適合熟悉地圖與技能手感。",
	"normal": "標準：雙方 Bot 照標準賽場節奏運作。",
	"hard": "挑戰：高壓競技節奏，Bot 救人、拉扯與控場最積極。"
}

const HELP_HUNTER := "WASD 移動・左鍵 普攻／氣球刀\nE 攝縛／拘束／破板／跨越\nQ 波動／衝撞・R 點選烈波／合獵\nF 爆波／同噬\n足跡：心跳內移動會留下腳印\n青＝單人・琥珀＝2 人以上交疊"
const HELP_SURVIVOR := "WASD 移動\n停下按住 E：解印／開陣／救援／調息／放板\n移動＋E：跨越\nQ 埋地／踐踏／盾擋／旋風突進／自修律動\nR 死靈法杖／土堡／二連劍擊／傳導減 CD"
const HELP_DEPLOY := "開局前 4×3 先後手選點\n每局隨機啟用 NW／SE 深淵地下室\n回放：點「精彩回放劇院」即可用\n3D 導播視角重播高燃名局"

var _side := "regulator"
var _diff := "normal"
var _hunter_role := "wave_warden"
var _surv_role := "revenant"
var _use_deploy_ui := true
var _bo1_on := true
var _bo1_btns := {}
var _bo1_desc: Label
var _seed_text := "123456"
var _card_reg: Button
var _card_surv: Button
var _h_role_btns := {}
var _s_role_btns := {}
var _role_desc: Label
var _diff_btns := {}
var _deploy_btns := {}
var _diff_desc: Label
var _seed_edit: LineEdit
var _start_btn: Button
var _rnd_btn: Button
var _help_btn: Button
var _help_overlay: Control
var _hover_t := 0.0

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()
	visible = false

func _build() -> void:
	# 背景暗角（左側與頂部加深，讓 3D 站景從右側透出）
	var bg := ColorRect.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = BG_SHADER
	var sm := ShaderMaterial.new()
	sm.shader = sh
	bg.material = sm
	add_child(bg)

	# 右上角：操作說明按鈕＋徽章
	var top_right := HBoxContainer.new()
	top_right.anchor_left = 1.0
	top_right.anchor_right = 1.0
	top_right.offset_left = -660
	top_right.offset_right = -28
	top_right.offset_top = 22
	top_right.offset_bottom = 54
	top_right.alignment = BoxContainer.ALIGNMENT_END
	top_right.add_theme_constant_override("separation", 10)
	add_child(top_right)
	_help_btn = _pill_button("？ 操作說明", UiKit.C_CYAN)
	_help_btn.pressed.connect(_on_help_toggle)
	top_right.add_child(_help_btn)
	top_right.add_child(_pill("3D 玩家視角", UiKit.C_CYAN))
	top_right.add_child(_pill("規則引擎 v%s" % StationRules.VERSION, UiKit.C_MINT))
	top_right.add_child(_pill("Godot 4.6", UiKit.C_AMBER))

	# 右下角場景說明（半透明底，不擋 3D 主體）
	var scene_bar := HBoxContainer.new()
	scene_bar.anchor_left = 0.0
	scene_bar.anchor_right = 1.0
	scene_bar.anchor_top = 1.0
	scene_bar.anchor_bottom = 1.0
	scene_bar.offset_left = 0
	scene_bar.offset_right = -28
	scene_bar.offset_top = -48
	scene_bar.offset_bottom = -16
	scene_bar.alignment = BoxContainer.ALIGNMENT_END
	scene_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(scene_bar)
	var scene_pill := UiKit.make_panel(Color(0.012, 0.028, 0.045, 0.66), Color(1, 1, 1, 0.08), 15, 14, 5)
	scene_pill.add_child(UiKit.label("地圖：永夜小鎮・3D 氣象站環繞展示（1 裁決者 vs 4 破陣者）", 12, Color(1, 1, 1, 0.62)))
	scene_bar.add_child(scene_pill)

	# 主面板（左側固定寬度、上下留 22px；標題／設定捲動區／底部動作列三段）
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiKit.stylebox(Color(0.018, 0.042, 0.066, 0.90), Color(0.45, 0.86, 0.92, 0.24), 20, 1, 24, 18))
	panel.anchor_left = 0.0
	panel.anchor_right = 0.0
	panel.anchor_top = 0.0
	panel.anchor_bottom = 1.0
	panel.offset_left = 32
	panel.offset_top = 22
	panel.offset_right = 716
	panel.offset_bottom = -22
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(panel)

	var root_v := VBoxContainer.new()
	root_v.add_theme_constant_override("separation", 8)
	panel.add_child(root_v)

	# ── 標題區（固定） ──
	var kicker := UiKit.label("SEALBREAKER ARENA  //  1 vs 4 ASYMMETRIC COMPETITIVE", 12, UiKit.C_CYAN, true)
	root_v.add_child(kicker)
	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 10)
	title_row.add_child(UiKit.label("封界競技", 44, UiKit.C_TEXT, true))
	var title_tag := UiKit.label("3D", 24, UiKit.C_AMBER, true)
	title_tag.size_flags_vertical = Control.SIZE_SHRINK_END
	title_row.add_child(title_tag)
	root_v.add_child(title_row)
	var tagline := UiKit.label("非對稱 1 vs 4 對抗・6 破陣者池 vs 2 裁決者池・BO1 禁選・12 格先後手選點・解封 5 座封印石撤離", 13, UiKit.C_DIM)
	tagline.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root_v.add_child(tagline)
	root_v.add_child(UiKit.hsep(Color(1, 1, 1, 0.09), 1))

	# ── 設定捲動區（1600×900 下完整顯示、不出現捲軸；720p 才需滑動） ──
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_v.add_child(scroll)
	_style_scrollbar(scroll)

	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 10)
	scroll.add_child(v)

	# ① 陣營
	v.add_child(_sec_header("① 選擇陣營", "你選一邊出戰，另一邊由 Bot 擔當"))
	var cards := HBoxContainer.new()
	cards.add_theme_constant_override("separation", 12)
	v.add_child(cards)
	_card_reg = _side_card("regulator")
	_card_surv = _side_card("surveyor")
	cards.add_child(_card_reg)
	cards.add_child(_card_surv)

	# ② 出戰角色（2 裁決者＋6 破陣者池）
	v.add_child(_sec_header("② 出戰角色", "2 裁決者・6 破陣者池（BO1 禁選後 4 人出戰）"))
	var hrole_row := HBoxContainer.new()
	hrole_row.add_theme_constant_override("separation", 6)
	v.add_child(hrole_row)
	hrole_row.add_child(_row_tag("裁決者", UiKit.C_RED.lightened(0.2), 54.0))
	for hid in Roles.HUNTER_ORDER:
		var hinfo: Dictionary = Roles.hunter_info(hid)
		var hb := Button.new()
		hb.text = "%s（%s）" % [str(hinfo["name"]), str(hinfo["tag"])]
		hb.custom_minimum_size = Vector2(0, 34)
		hb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hb.clip_text = true
		hb.pressed.connect(_on_h_role.bind(hid))
		hrole_row.add_child(hb)
		_h_role_btns[hid] = hb

	var srole_row := HBoxContainer.new()
	srole_row.add_theme_constant_override("separation", 6)
	v.add_child(srole_row)
	srole_row.add_child(_row_tag("破陣者", UiKit.C_CYAN.lightened(0.2), 54.0))
	for sid in Roles.SURVIVOR_ORDER:
		var sinfo: Dictionary = Roles.survivor_info(sid)
		var sb2 := Button.new()
		sb2.text = str(sinfo["name"])
		sb2.custom_minimum_size = Vector2(0, 34)
		sb2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sb2.clip_text = true
		sb2.pressed.connect(_on_s_role.bind(sid))
		srole_row.add_child(sb2)
		_s_role_btns[sid] = sb2

	_role_desc = UiKit.label("", 12, UiKit.C_AMBER.lightened(0.15))
	_role_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_role_desc.custom_minimum_size = Vector2(0, 36)
	v.add_child(_role_desc)

	# ③ 對局設定：難度＋種子同一列，右側說明跟著難度切換
	var hdr3 := _sec_header("③ 對局設定", "")
	_diff_desc = UiKit.label("", 12, UiKit.C_DIM)
	_diff_desc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_diff_desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_diff_desc.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_diff_desc.clip_text = true
	hdr3.add_child(_diff_desc)
	v.add_child(hdr3)

	var row3 := HBoxContainer.new()
	row3.add_theme_constant_override("separation", 6)
	v.add_child(row3)
	row3.add_child(_row_tag("難度", UiKit.C_DIM.lightened(0.15), 32.0))
	for d in [["easy", "休閒"], ["normal", "標準"], ["hard", "挑戰"]]:
		var b := Button.new()
		b.text = str(d[1])
		b.custom_minimum_size = Vector2(0, 34)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(_on_diff.bind(str(d[0])))
		row3.add_child(b)
		_diff_btns[str(d[0])] = b
	row3.add_child(UiKit.spacer(10, 0))
	row3.add_child(_row_tag("種子", UiKit.C_DIM.lightened(0.15), 30.0))
	_seed_edit = LineEdit.new()
	_seed_edit.text = _seed_text
	_seed_edit.max_length = 9
	_seed_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_seed_edit.custom_minimum_size = Vector2(112, 34)
	_seed_edit.add_theme_font_override("font", UiKit.font_bold)
	_seed_edit.add_theme_font_size_override("font_size", 16)
	_seed_edit.add_theme_color_override("font_color", UiKit.C_TEXT)
	_seed_edit.add_theme_color_override("caret_color", UiKit.C_CYAN)
	_seed_edit.add_theme_stylebox_override("normal", UiKit.stylebox(Color(1, 1, 1, 0.05), Color(1, 1, 1, 0.16), 10, 1, 10, 5))
	_seed_edit.add_theme_stylebox_override("focus", UiKit.stylebox(Color(1, 1, 1, 0.07), Color(0.37, 0.88, 0.90, 0.8), 10, 1, 10, 5))
	row3.add_child(_seed_edit)
	var rnd_btn := Button.new()
	rnd_btn.text = "隨機"
	rnd_btn.custom_minimum_size = Vector2(64, 34)
	rnd_btn.pressed.connect(_on_random_seed)
	row3.add_child(rnd_btn)
	_rnd_btn = rnd_btn

	# ④ 12 格（4×3）先後手區域選點切換
	var row4 := HBoxContainer.new()
	row4.add_theme_constant_override("separation", 6)
	v.add_child(row4)
	row4.add_child(_step_label("④ 12 格區域選點"))
	for dp in [[true, "互動選點（破陣者先→裁決者後）"], [false, "自動選點直接開戰"]]:
		var sb := Button.new()
		sb.text = str(dp[1])
		sb.custom_minimum_size = Vector2(0, 34)
		sb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sb.clip_text = true
		sb.pressed.connect(_on_deploy_mode.bind(bool(dp[0])))
		row4.add_child(sb)
		_deploy_btns[bool(dp[0])] = sb

	# ⑤ BO1 禁選規則切換（6 破陣者池禁 2 → 4 出戰；2 裁決者池禁 1 → 1 出戰）
	var row5 := HBoxContainer.new()
	row5.add_theme_constant_override("separation", 6)
	v.add_child(row5)
	row5.add_child(_step_label("⑤ BO1 禁選"))
	for bp in [[true, "BO1 禁選（6 池禁 2→4 人出戰）"], [false, "自由出戰（自選 4 名破陣者）"]]:
		var bb := Button.new()
		bb.text = str(bp[1])
		bb.custom_minimum_size = Vector2(0, 34)
		bb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bb.clip_text = true
		bb.pressed.connect(_on_bo1_mode.bind(bool(bp[0])))
		row5.add_child(bb)
		_bo1_btns[bool(bp[0])] = bb
	_bo1_desc = UiKit.label("", 12, UiKit.C_DIM)
	_bo1_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_bo1_desc)

	# ── 底部動作列（固定，永遠可見） ──
	root_v.add_child(UiKit.hsep(Color(1, 1, 1, 0.09), 1))
	var act_row := HBoxContainer.new()
	act_row.add_theme_constant_override("separation", 10)
	root_v.add_child(act_row)
	_start_btn = Button.new()
	_start_btn.text = "▶  開始對局"
	_start_btn.custom_minimum_size = Vector2(0, 54)
	_start_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UiKit.style_button(_start_btn, "primary", UiKit.C_CYAN, 22)
	_start_btn.pressed.connect(_on_start)
	act_row.add_child(_start_btn)

	var rep_btn := Button.new()
	rep_btn.text = "◉  精彩回放劇院"
	rep_btn.custom_minimum_size = Vector2(204, 54)
	UiKit.style_button(rep_btn, "gold", UiKit.C_AMBER, 18)
	rep_btn.pressed.connect(func(): replay_pressed.emit())
	act_row.add_child(rep_btn)

	var enter_hint := UiKit.label("Enter 快速開戰・對局中 Esc 暫停・中途退出自動存診斷回放・右上「？操作說明」看完整鍵位", 12, UiKit.C_FAINT)
	enter_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	enter_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root_v.add_child(enter_hint)

	_build_help_overlay()
	_refresh()

func _build_help_overlay() -> void:
	_help_overlay = Control.new()
	_help_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_help_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_help_overlay.visible = false
	add_child(_help_overlay)

	var dim := ColorRect.new()
	dim.color = Color(0.008, 0.02, 0.035, 0.78)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_help_overlay.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_help_overlay.add_child(center)

	var card := UiKit.make_panel(Color(0.024, 0.055, 0.082, 0.98), Color(0.45, 0.86, 0.92, 0.34), 18, 28, 22)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.custom_minimum_size = Vector2(1120, 0)
	center.add_child(card)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	card.add_child(v)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	v.add_child(head)
	head.add_child(UiKit.label("操作說明", 24, UiKit.C_TEXT, true))
	var sub := UiKit.label("鍵盤＋滑鼠操作・3D 導播回放・12 格先後手選點", 13, UiKit.C_FAINT)
	sub.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sub.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	head.add_child(sub)
	var close_btn := Button.new()
	close_btn.text = "關閉（Esc）"
	close_btn.custom_minimum_size = Vector2(128, 38)
	UiKit.style_button(close_btn, "ghost", UiKit.C_CYAN, 14)
	close_btn.pressed.connect(_on_help_toggle)
	head.add_child(close_btn)
	v.add_child(UiKit.hsep(Color(1, 1, 1, 0.09), 1))

	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 24)
	v.add_child(cols)
	cols.add_child(_ctrl_block("裁決者", UiKit.C_RED, HELP_HUNTER))
	cols.add_child(_ctrl_block("破陣者 1", UiKit.C_CYAN, HELP_SURVIVOR))
	cols.add_child(_ctrl_block("12 格區域選點與 3D 回放", UiKit.C_AMBER, HELP_DEPLOY))

	var foot := UiKit.label("按 Esc、點「關閉」或再按右上「？操作說明」即可回到主選單", 12, UiKit.C_FAINT)
	foot.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(foot)

func _on_help_toggle() -> void:
	if _help_overlay == null:
		return
	_help_overlay.visible = not _help_overlay.visible

func _pill(text: String, col: Color) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UiKit.stylebox(Color(col.r * 0.14, col.g * 0.14, col.b * 0.14, 0.82), Color(col.r, col.g, col.b, 0.45), 20, 1, 14, 5))
	p.add_child(UiKit.label(text, 13, col.lightened(0.25), true))
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p

func _pill_button(text: String, col: Color) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_stylebox_override("normal", UiKit.stylebox(Color(col.r * 0.14, col.g * 0.14, col.b * 0.14, 0.82), Color(col.r, col.g, col.b, 0.45), 20, 1, 15, 5))
	b.add_theme_stylebox_override("hover", UiKit.stylebox(Color(col.r * 0.30, col.g * 0.30, col.b * 0.30, 0.92), Color(col.r, col.g, col.b, 0.90), 20, 1, 15, 5))
	b.add_theme_stylebox_override("pressed", UiKit.stylebox(Color(col.r * 0.40, col.g * 0.40, col.b * 0.40, 0.95), Color(col.r, col.g, col.b, 1.0), 20, 1, 15, 5))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.add_theme_font_override("font", UiKit.font_bold)
	b.add_theme_font_size_override("font_size", 13)
	var fnt := col.lightened(0.25)
	b.add_theme_color_override("font_color", fnt)
	b.add_theme_color_override("font_hover_color", fnt)
	b.add_theme_color_override("font_pressed_color", fnt)
	b.add_theme_color_override("font_focus_color", fnt)
	return b

func _style_scrollbar(scroll: ScrollContainer) -> void:
	var vb := scroll.get_v_scroll_bar()
	vb.custom_minimum_size = Vector2(6, 0)
	var track := UiKit.stylebox(Color(1, 1, 1, 0.035), Color(1, 1, 1, 0), 3, 0, 0, 0)
	vb.add_theme_stylebox_override("scroll", track)
	vb.add_theme_stylebox_override("scroll_focus", track)
	vb.add_theme_stylebox_override("grabber", UiKit.stylebox(Color(1, 1, 1, 0.16), Color(1, 1, 1, 0), 3, 0, 0, 0))
	vb.add_theme_stylebox_override("grabber_highlight", UiKit.stylebox(Color(0.45, 0.86, 0.92, 0.42), Color(1, 1, 1, 0), 3, 0, 0, 0))
	vb.add_theme_stylebox_override("grabber_pressed", UiKit.stylebox(Color(0.45, 0.86, 0.92, 0.60), Color(1, 1, 1, 0), 3, 0, 0, 0))

func _sec_header(text: String, hint: String) -> HBoxContainer:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 10)
	hb.add_child(UiKit.label(text, 15, UiKit.C_CYAN.lightened(0.1), true))
	if hint != "":
		var hl := UiKit.label(hint, 12, UiKit.C_FAINT)
		hl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		hl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		hb.add_child(hl)
	return hb

func _step_label(text: String) -> Label:
	var l := UiKit.label(text, 15, UiKit.C_CYAN.lightened(0.1), true)
	l.custom_minimum_size = Vector2(148, 0)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l

func _row_tag(text: String, col: Color, width: float) -> Label:
	var l := UiKit.label(text, 13, col, true)
	l.custom_minimum_size = Vector2(width, 0)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l

func _side_card(side: String) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(0, 94)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.clip_contents = true
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.pressed.connect(_on_side.bind(side))
	var v := VBoxContainer.new()
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	v.offset_left = 14
	v.offset_right = -12
	v.offset_top = 10
	v.offset_bottom = -8
	v.add_theme_constant_override("separation", 3)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(v)
	if side == "regulator":
		var head := HBoxContainer.new()
		head.add_theme_constant_override("separation", 8)
		head.mouse_filter = Control.MOUSE_FILTER_IGNORE
		head.add_child(UiKit.label("● 裁決者", 19, UiKit.C_RED.lightened(0.18), true))
		var tag := UiKit.label("你 vs 4 Bot", 12, UiKit.C_FAINT)
		tag.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		head.add_child(tag)
		v.add_child(head)
		v.add_child(_card_line("直線除高垣外全圖可見，低牆透視輪廓", UiKit.C_TEXT))
		v.add_child(_card_line("普攻／氣球刀／技能控場，封逐 3～4 人", UiKit.C_MINT.lightened(0.1)))
	else:
		var head2 := HBoxContainer.new()
		head2.add_theme_constant_override("separation", 8)
		head2.mouse_filter = Control.MOUSE_FILTER_IGNORE
		head2.add_child(UiKit.label("● 破陣者 1（你）", 19, UiKit.C_CYAN.lightened(0.15), true))
		var tag2 := UiKit.label("＋3 Bot 隊友", 12, UiKit.C_FAINT)
		tag2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tag2.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		head2.add_child(tag2)
		v.add_child(head2)
		v.add_child(_card_line("分路解封 5/7 座封印石，啟動傳送陣撤離", UiKit.C_TEXT))
		v.add_child(_card_line("板窗牽制・救人扛傷，3～4 人撤離即勝", UiKit.C_MINT.lightened(0.1)))
	return b

func _card_line(text: String, col: Color) -> Label:
	return UiKit.label("・" + text, 12, col)

func _ctrl_block(title: String, col: Color, body: String) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(UiKit.label(title, 15, col.lightened(0.15), true))
	var l := UiKit.label(body, 13, UiKit.C_DIM)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(l)
	return v

func _tighten_h(b: Button, pad_h: float) -> void:
	for k in ["normal", "hover", "pressed", "disabled"]:
		var sb: StyleBoxFlat = b.get_theme_stylebox(k) as StyleBoxFlat
		if sb != null:
			sb.content_margin_left = pad_h
			sb.content_margin_right = pad_h

func _refresh() -> void:
	UiKit.style_button(_card_reg, "card_on" if _side == "regulator" else "card", UiKit.C_RED, 16)
	UiKit.style_button(_card_surv, "card_on" if _side == "surveyor" else "card", UiKit.C_CYAN, 16)
	for hid in _h_role_btns:
		var hb: Button = _h_role_btns[hid]
		UiKit.style_button(hb, "tab_on" if hid == _hunter_role else "tab", UiKit.C_RED, 13)
		_tighten_h(hb, 10.0)
	for sid in _s_role_btns:
		var sb: Button = _s_role_btns[sid]
		UiKit.style_button(sb, "tab_on" if sid == _surv_role else "tab", UiKit.C_CYAN, 13)
		_tighten_h(sb, 6.0)
	for d in _diff_btns:
		var db: Button = _diff_btns[d]
		UiKit.style_button(db, "tab_on" if d == _diff else "tab", UiKit.C_CYAN, 13)
		_tighten_h(db, 8.0)
	for dk in _deploy_btns:
		var pb: Button = _deploy_btns[dk]
		UiKit.style_button(pb, "tab_on" if bool(dk) == _use_deploy_ui else "tab", UiKit.C_AMBER, 13)
		_tighten_h(pb, 8.0)
	for bk in _bo1_btns:
		var bb: Button = _bo1_btns[bk]
		UiKit.style_button(bb, "tab_on" if bool(bk) == _bo1_on else "tab", UiKit.C_AMBER, 13)
		_tighten_h(bb, 8.0)
	if _rnd_btn != null:
		UiKit.style_button(_rnd_btn, "ghost", UiKit.C_CYAN, 13)
		_tighten_h(_rnd_btn, 8.0)
	if _bo1_desc != null:
		_bo1_desc.text = "BO1 禁選：裁決者禁 2 名破陣者（6→4 出戰）；破陣者禁 1 名裁決者（2→1 出戰）。你點選的角色受保護，其餘依種子洗牌禁選。" if _bo1_on else "自由出戰：直接以目前 4 名預設破陣者與所選裁決者開局，可在 12 格選點前調整。"
	if _side == "regulator":
		_role_desc.text = "【%s】%s" % [str(Roles.hunter_info(_hunter_role)["name"]), str(Roles.hunter_info(_hunter_role)["desc"])]
	else:
		_role_desc.text = "【%s】%s" % [str(Roles.survivor_info(_surv_role)["name"]), str(Roles.survivor_info(_surv_role)["desc"])]
	_diff_desc.text = str(DIFF_INFO.get(_diff, ""))
	_seed_edit.text = _seed_text

func _on_h_role(rid: String) -> void:
	_hunter_role = rid
	_refresh()

func _on_s_role(rid: String) -> void:
	_surv_role = rid
	_refresh()

func _on_deploy_mode(use_ui: bool) -> void:
	_use_deploy_ui = use_ui
	_refresh()

func _on_bo1_mode(on: bool) -> void:
	_bo1_on = on
	_refresh()

func _build_surv_squad() -> Array:
	# 自由出戰時的預設 4 人名單：玩家所選角色 + 池中其餘角色補滿 4 人；BO1 時此首位角色受保護不被禁
	var squad: Array = [_surv_role]
	for cand in Roles.SURVIVOR_ORDER:
		if squad.size() >= 4:
			break
		if not (cand in squad):
			squad.append(cand)
	return squad

func _on_side(side: String) -> void:
	_side = side
	_refresh()

func _on_diff(d: String) -> void:
	_diff = d
	_refresh()

func _on_random_seed() -> void:
	_seed_text = str(randi_range(100000, 999999))
	_seed_edit.text = _seed_text

func _seed_value() -> int:
	var s := _seed_edit.text.strip_edges()
	var digits := ""
	for i in range(s.length()):
		var ch := s[i]
		if ch >= "0" and ch <= "9":
			digits += ch
	if digits == "":
		return randi_range(100000, 999999)
	var v := int(digits)
	if v <= 0:
		v = 1
	return v

func _on_start() -> void:
	if _help_overlay != null:
		_help_overlay.visible = false
	_seed_text = str(_seed_value())
	_seed_edit.text = _seed_text
	start_pressed.emit(_side, _diff, _seed_value(), _hunter_role, _build_surv_squad(), _use_deploy_ui, _bo1_on)

func open(side: String = "", difficulty: String = "", random_seed: bool = true) -> void:
	if side != "":
		_side = side
	if difficulty != "":
		_diff = difficulty
	if random_seed:
		_seed_text = str(randi_range(100000, 999999))
	if _help_overlay != null:
		_help_overlay.visible = false
	visible = true
	_refresh()

func _unhandled_key_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var ke := event as InputEventKey
		if _help_overlay != null and _help_overlay.visible:
			if ke.keycode == KEY_ESCAPE:
				get_viewport().set_input_as_handled()
				_help_overlay.visible = false
			return
		if ke.keycode == KEY_ENTER or ke.keycode == KEY_KP_ENTER:
			if not _seed_edit.has_focus():
				get_viewport().set_input_as_handled()
				_on_start()
			elif ke.keycode == KEY_ENTER:
				_seed_edit.release_focus()
				_on_start()
