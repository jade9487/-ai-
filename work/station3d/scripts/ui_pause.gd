class_name UiPause
extends Control
## 暫停覆蓋層：凍結規則時間，提供繼續／重新開始／回主選單與操作速查。

signal resume_pressed
signal restart_pressed
signal quit_pressed

var _info: Label
var _resume_btn: Button

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	process_mode = Node.PROCESS_MODE_ALWAYS
	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.008, 0.02, 0.035, 0.74)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiKit.stylebox(Color(0.02, 0.048, 0.075, 0.97), Color(0.45, 0.86, 0.92, 0.30), 22, 1, 34, 26))
	panel.custom_minimum_size = Vector2(580, 0)
	center.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	panel.add_child(v)
	v.add_child(UiKit.label("PAUSED  //  對局已凍結", 13, UiKit.C_CYAN, true))
	var title := UiKit.label("已暫停", 44, UiKit.C_TEXT, true)
	v.add_child(title)
	_info = UiKit.label("", 15, UiKit.C_DIM)
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_info)
	v.add_child(UiKit.hsep(Color(1, 1, 1, 0.09), 1))

	_resume_btn = Button.new()
	_resume_btn.text = "▶  繼續對局（Esc）"
	_resume_btn.custom_minimum_size = Vector2(0, 54)
	UiKit.style_button(_resume_btn, "primary", UiKit.C_CYAN, 21)
	_resume_btn.pressed.connect(func() -> void: resume_pressed.emit())
	v.add_child(_resume_btn)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	v.add_child(row)
	var restart := Button.new()
	restart.text = "重新開始（同設定・新種子）"
	restart.custom_minimum_size = Vector2(0, 46)
	restart.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UiKit.style_button(restart, "secondary", UiKit.C_AMBER, 16)
	restart.pressed.connect(func() -> void: restart_pressed.emit())
	row.add_child(restart)
	var quit := Button.new()
	quit.text = "回主選單"
	quit.custom_minimum_size = Vector2(0, 46)
	quit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UiKit.style_button(quit, "ghost", UiKit.C_RED, 16)
	quit.pressed.connect(func() -> void: quit_pressed.emit())
	row.add_child(quit)

	v.add_child(UiKit.hsep(Color(1, 1, 1, 0.09), 1))
	v.add_child(UiKit.label("操作速查", 15, UiKit.C_CYAN.lightened(0.1), true))
	v.add_child(_line("裁決者", UiKit.C_RED, "WASD 移動・左鍵普攻/氣球刀・E 攝縛/拘束/破板/跨越・Q 波動/衝撞・R 全景滑鼠點選烈波/合獵・F 爆波/同噬"))
	v.add_child(_line("破陣者 1", UiKit.C_CYAN, "WASD 移動・停下按住 E 解印/開陣/救援/調息/放板・移動+E 跨越・Q 埋地/踐踏/盾檔・R 死靈法杖/土堡/劍擊"))
	v.add_child(_line("黑盒子回放", UiKit.C_AMBER, "Esc／P 暫停・中途按「重新開始」或「回主選單」會自動存診斷回放至 .playtest/replays/"))
	visible = false

func _line(tag: String, col: Color, body: String) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	var t := UiKit.label(tag, 14, col.lightened(0.15), true)
	t.custom_minimum_size = Vector2(92, 0)
	h.add_child(t)
	var b := UiKit.label(body, 14, UiKit.C_DIM)
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(b)
	return h

func open(info_line: String) -> void:
	_info.text = info_line
	visible = true
