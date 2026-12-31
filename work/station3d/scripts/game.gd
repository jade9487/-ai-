extends Node
## 失序氣象站 3D v0.2.0｜主控腳本
## 規則：StationRules（56×42 大地圖、機台 7 選 5、2 大門、板窗、擦刀、震懾、拘束椅、無霧區）

const STEP := 1.0 / 60.0
const TILE := 3.6
const ReplayIOScript := preload("res://scripts/replay_io.gd")
const UiDeployScript := preload("res://scripts/ui_deploy.gd")
const UiReplayScript := preload("res://scripts/ui_replay.gd")
const Roles := preload("res://scripts/roles.gd")

enum Mode { MENU, DEPLOY, PLAYING, PAUSED, SUMMARY, REPLAY }

var world: World
var cam: CameraRig
var ui_layer: CanvasLayer
var ui_root: Control
var hud: UiHud
var menu: UiMenu
var deploy_ui
var replay_ui
var pause_ui: UiPause
var _last_saved_json := ""

var mode: int = Mode.MENU
var _state: Dictionary = {}
var _controllers: Dictionary = {}
var _side := "regulator"
var _difficulty := "normal"
var _seed_val := 0
var _spawn_idx := -1
var _hunter_role := "wave_warden"
var _surv_roles: Array = ["revenant", "rockwall_guardian", "knight", "base_runner"]
var _surv_cells: Array = []
var _hunter_cell := -1
var _auto_play := false
var _fast := 1
var _bo1_enabled := false
var _bo1_bans: Dictionary = {}
var _quit_after := 0.0
var _acc := 0.0
var _hitstop_t := 0.0
var _ev_count := 0
var _mouse_captured := false
var _mouse_down := false
var _replay_rmb := false
var _q_skill1 := false
var _q_skill2 := false
var _q_skill3 := false
var _q_trait := false
var _q_talent := false
var _q_skill2_target := ""
var _q_skill2_pos := Vector2(-1.0, -1.0)
var _wide_aim_mode := false
var _wide_targets: Array = []
var _wide_idx := 0
var _wide_cursor_pos := Vector2(28.0, 21.0)
var _end_overlay: PanelContainer
var _end_label: Label
var _opt := {}
var _replay = ReplayIOScript.new()

func _ready() -> void:
	_parse_args()
	get_window().title = "封界競技 3D｜56×42 非對稱競技（12格選點・3D 導播回放）"
	world = World.new()
	world.name = "World"
	add_child(world)
	cam = CameraRig.new()
	cam.name = "CameraRig"
	add_child(cam)

	ui_layer = CanvasLayer.new()
	ui_layer.layer = 10
	add_child(ui_layer)
	ui_root = Control.new()
	ui_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_root.theme = UiKit.make_theme()
	ui_layer.add_child(ui_root)

	hud = UiHud.new()
	ui_root.add_child(hud)
	hud.bind_world(world)
	hud.shake_requested.connect(func(a: float): cam.add_shake(a))
	hud.spectate_target_clicked.connect(func(aid: String):
		if mode == Mode.REPLAY and replay_ui != null:
			replay_ui.select_portrait(aid)
	)

	menu = UiMenu.new()
	ui_root.add_child(menu)
	menu.start_pressed.connect(_on_menu_start)
	menu.replay_pressed.connect(_enter_replay_theater)

	deploy_ui = UiDeployScript.new()
	ui_root.add_child(deploy_ui)
	deploy_ui.deploy_confirmed.connect(_on_deploy_confirmed)
	deploy_ui.deploy_cancelled.connect(_enter_menu)

	replay_ui = UiReplayScript.new()
	ui_root.add_child(replay_ui)
	replay_ui.back_to_menu.connect(_enter_menu)
	replay_ui.replay_loaded.connect(func(_st: Dictionary):
		world.reset_round()
		hud.reset_round()
	)

	pause_ui = UiPause.new()
	ui_root.add_child(pause_ui)
	pause_ui.resume_pressed.connect(_resume_game)
	pause_ui.restart_pressed.connect(func():
		_save_partial_replay("restart")
		_start_match(_side, _difficulty, _seed_val + 1, _auto_play, _fast, _spawn_idx, [], -1)
	)
	pause_ui.quit_pressed.connect(func():
		_save_partial_replay("quit")
		_enter_menu()
	)

	_build_end_overlay()
	_enter_menu()

	if _opt.has("play") or _opt.has("auto") or _opt.has("role"):
		var s := str(_opt.get("role", _opt.get("play", _opt.get("auto", "regulator"))))
		if s == "human_reg":
			s = "regulator"
		elif s == "human_surv":
			s = "survivor"
		var d := str(_opt.get("difficulty", "normal"))
		var sv := int(_opt.get("seed", Time.get_unix_time_from_system()))
		var ap := str(_opt.get("autoplay", "0")) == "1"
		var f := int(_opt.get("fast", 1))
		var spi := int(_opt.get("spawn", -1))
		var cli_hunter := str(_opt.get("hunter", _hunter_role))
		var cli_survs: Array = _surv_roles.duplicate()
		if _opt.has("survivors"):
			cli_survs.clear()
			for part in str(_opt["survivors"]).split(",", false):
				var pid_s := part.strip_edges()
				if pid_s != "":
					cli_survs.append(pid_s)
		_bo1_enabled = str(_opt.get("bo1", "0")) == "1"
		_bo1_bans = {}
		if _bo1_enabled:
			var hb_cli: Array = []
			var sb_cli: Array = []
			if _opt.has("ban-survivors"):
				for part2 in str(_opt["ban-survivors"]).split(",", false):
					if part2.strip_edges() != "":
						hb_cli.append(part2.strip_edges())
			if _opt.has("ban-hunter"):
				for part3 in str(_opt["ban-hunter"]).split(",", false):
					if part3.strip_edges() != "":
						sb_cli.append(part3.strip_edges())
			var res_cli: Dictionary = Roles.resolve_bo1_bans(sv, {
				"hunter_bans": hb_cli if hb_cli.size() > 0 else null,
				"survivor_bans": sb_cli if sb_cli.size() > 0 else null,
				"protected_survivor": str(cli_survs[0]) if s == "survivor" and not cli_survs.is_empty() else "",
				"protected_hunter": cli_hunter
			})
			_bo1_bans = res_cli
			cli_hunter = str(res_cli["hunter"])
			cli_survs = res_cli["survivors"].duplicate()
			print("[cli] bo1 hunter_bans=%s survivor_bans=%s -> hunter=%s survivors=%s" % [str(res_cli["hunter_bans"]), str(res_cli["survivor_bans"]), cli_hunter, str(cli_survs)])
		_hunter_role = cli_hunter
		if not cli_survs.is_empty():
			_surv_roles = cli_survs.duplicate()
		_quit_after = float(str(_opt.get("quit-after", "0")))
		if _quit_after > 0.0:
			ap = true
		_start_match(s, d, sv, ap, maxi(1, f), spi, [], -1)
		print("[cli] start side=%s hunter=%s survivors=%s bo1=%s quit_after=%.1f" % [_side, _hunter_role, str(_surv_roles), str(_bo1_enabled), _quit_after])

func _build_end_overlay() -> void:
	_end_overlay = PanelContainer.new()
	_end_overlay.add_theme_stylebox_override("panel", UiKit.stylebox(Color(0.02, 0.045, 0.072, 0.95), Color(0.95, 0.78, 0.30, 0.55), 20, 2, 32, 26))
	_end_overlay.anchor_left = 0.5
	_end_overlay.anchor_right = 0.5
	_end_overlay.anchor_top = 0.5
	_end_overlay.anchor_bottom = 0.5
	_end_overlay.offset_left = -310
	_end_overlay.offset_right = 310
	_end_overlay.offset_top = -175
	_end_overlay.offset_bottom = 175
	_end_overlay.visible = false
	ui_root.add_child(_end_overlay)

	var vb := VBoxContainer.new()
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 18)
	_end_overlay.add_child(vb)

	_end_label = Label.new()
	_end_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_end_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_end_label.add_theme_font_override("font", UiKit.font_bold)
	_end_label.add_theme_font_size_override("font_size", 21)
	_end_label.add_theme_color_override("font_color", UiKit.C_TEXT)
	vb.add_child(_end_label)

	var hb := HBoxContainer.new()
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_theme_constant_override("separation", 12)
	vb.add_child(hb)

	var btn_again := Button.new()
	btn_again.text = "▶ 再來一場"
	btn_again.custom_minimum_size = Vector2(146, 46)
	UiKit.style_button(btn_again, "primary", UiKit.C_CYAN, 16)
	btn_again.pressed.connect(func(): _start_match(_side, _difficulty, _seed_val + 1, _auto_play, _fast, _spawn_idx, [], -1))
	hb.add_child(btn_again)

	var btn_watch := Button.new()
	btn_watch.text = "🎬 看本局 3D 回放"
	btn_watch.custom_minimum_size = Vector2(176, 46)
	UiKit.style_button(btn_watch, "gold", UiKit.C_AMBER, 16)
	btn_watch.pressed.connect(func():
		if _last_saved_json != "":
			_enter_replay_theater(_last_saved_json)
		else:
			_enter_replay_theater("")
	)
	hb.add_child(btn_watch)

	var btn_menu := Button.new()
	btn_menu.text = "回主選單"
	btn_menu.custom_minimum_size = Vector2(120, 46)
	UiKit.style_button(btn_menu, "ghost", UiKit.C_RED, 16)
	btn_menu.pressed.connect(_enter_menu)
	hb.add_child(btn_menu)

func _parse_args() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--"):
			var kv := a.substr(2).split("=", false, 1)
			if kv.size() == 2:
				_opt[kv[0]] = kv[1]
			else:
				_opt[kv[0]] = "1"

func _enter_menu() -> void:
	mode = Mode.MENU
	_set_captured(false)
	menu.visible = true
	if deploy_ui != null:
		deploy_ui.visible = false
	if replay_ui != null:
		replay_ui.visible = false
	hud.visible = false
	hud.set_replay_minimap_visible(false)
	hud.set_replay_interactive(false, "")
	pause_ui.visible = false
	_end_overlay.visible = false
	_state = StationRules.create_match({"seed": 1, "hunter_role": _hunter_role, "survivor_roles": _surv_roles})
	_controllers = StationBots.create_controllers("normal")
	world.reset_round()
	cam.flyover(0.0, true)

func _enter_replay_theater(json_path: String = "") -> void:
	mode = Mode.REPLAY
	_set_captured(false)
	menu.visible = false
	if deploy_ui != null:
		deploy_ui.visible = false
	pause_ui.visible = false
	_end_overlay.visible = false
	hud.visible = false
	cam.end_flyover()
	if json_path != "":
		replay_ui.open_file(json_path)
	else:
		replay_ui.open_picker()

func _requested_town_map() -> String:
	var id := str(_opt.get("map", ""))
	return id if id in ["town_v01", "town_v02"] else ""

func _on_menu_start(side: String, difficulty: String, seed_val: int, hunter_role: String = "wave_warden", surv_roles: Array = [], use_deploy_ui: bool = true, bo1: bool = false) -> void:
	var norm_side := "regulator" if side == "regulator" else "survivor"
	_side = norm_side
	_difficulty = difficulty
	_seed_val = seed_val
	_hunter_role = hunter_role
	if not surv_roles.is_empty():
		_surv_roles = surv_roles.duplicate()
	_bo1_enabled = bo1
	_bo1_bans = {}
	if bo1:
		# BO1 禁選：保護玩家選用的角色（破陣者方選角排在 S1 由真人操控）
		var prot_s := str(_surv_roles[0]) if norm_side == "survivor" and not _surv_roles.is_empty() else ""
		_bo1_bans = Roles.resolve_bo1_bans(seed_val, {"protected_survivor": prot_s, "protected_hunter": hunter_role})
		_hunter_role = str(_bo1_bans["hunter"])
		_surv_roles = _bo1_bans["survivors"].duplicate()
	if not _requested_town_map().is_empty():
		_start_match(_side, _difficulty, _seed_val, false, 1)
		return
	if use_deploy_ui and deploy_ui != null:
		mode = Mode.DEPLOY
		menu.visible = false
		_set_captured(false)
		deploy_ui.open_for(_side, _seed_val, _hunter_role, _surv_roles)
	else:
		var sc: Array = Roles.bot_pick_survivor_cells(_seed_val)
		var hc: int = Roles.bot_pick_hunter_cell(sc, _seed_val)
		_start_match(_side, _difficulty, _seed_val, false, 1, -1, sc, hc)

func _on_deploy_confirmed(surv_cells: Array, hunter_cell: int) -> void:
	_start_match(_side, _difficulty, _seed_val, false, 1, -1, surv_cells, hunter_cell)

func _start_match(side: String, difficulty: String, seed_val: int, auto_play: bool, fast: int, spawn_idx: int = -1, surv_cells: Array = [], hunter_cell: int = -1) -> void:
	# 統一陣營字串：UiMenu / CLI 傳入 "surveyor" 時一律正規化為 "survivor"
	var norm_side := "regulator" if side == "regulator" else "survivor"
	_side = norm_side
	_difficulty = difficulty
	_seed_val = seed_val
	_spawn_idx = spawn_idx
	_surv_cells = surv_cells.duplicate()
	_hunter_cell = hunter_cell
	_auto_play = auto_play
	_fast = fast
	_acc = 0.0
	_ev_count = 0
	_q_skill1 = false
	_q_skill2 = false
	_q_skill3 = false
	_q_skill2_target = ""
	_q_skill2_pos = Vector2(-1.0, -1.0)
	_wide_aim_mode = false
	_wide_targets.clear()
	_wide_idx = 0
	world.set_wide_aim_target("")
	world.set_wide_aim_pos(Vector2(-1.0, -1.0))
	hud.set_wide_aim_overlay(false)
	mode = Mode.PLAYING
	menu.visible = false
	if deploy_ui != null:
		deploy_ui.visible = false
	pause_ui.visible = false
	_end_overlay.visible = false
	hud.visible = true
	hud.reset_round()
	world.reset_round()
	var match_opts: Dictionary = {
		"seed": seed_val,
		"human_side": null if auto_play else _side,
		"hunter_role": _hunter_role,
		"survivor_roles": _surv_roles
	}
	if _bo1_enabled:
		match_opts["bo1"] = true
		if not _bo1_bans.is_empty():
			match_opts["hunter_bans"] = _bo1_bans.get("hunter_bans", [])
			match_opts["survivor_bans"] = _bo1_bans.get("survivor_bans", [])
			if _side == "survivor" and not _surv_roles.is_empty():
				match_opts["protected_survivor"] = str(_surv_roles[0])
	_pixel_key = "."
	var town_id := _requested_town_map()
	if not town_id.is_empty():
		match_opts["map_id"] = town_id
	else:
		if not surv_cells.is_empty():
			match_opts["surv_cells"] = surv_cells
			match_opts["hunter_cell"] = hunter_cell
		elif spawn_idx >= 0:
			match_opts["spawn_preset"] = spawn_idx
		else:
			var sc_auto: Array = Roles.bot_pick_survivor_cells(seed_val)
			match_opts["surv_cells"] = sc_auto
			match_opts["hunter_cell"] = Roles.bot_pick_hunter_cell(sc_auto, seed_val)
	_state = StationRules.create_match(match_opts)
	if _state.is_empty() or not world._configure_map(_state.get("match_map", {})):
		push_error("無法開始對局：地圖載入失敗")
		_enter_menu()
		return
	cam.set_match_map(_state.get("match_map", {}))
	_controllers = StationBots.create_controllers(difficulty)
	_replay.begin(_state, _side, _difficulty, _auto_play, _spawn_idx)
	cam.end_flyover()
	var hid := "R" if _side == "regulator" else "S1"
	var hp := StationRules.get_player(_state, hid)
	cam.set_look(0.0 if _side == "regulator" else PI, 0.34)
	cam.snap_to(world.tw(float(hp["x"]), float(hp["y"])))
	_set_captured(not auto_play)

func _pause_game() -> void:
	if mode != Mode.PLAYING:
		return
	mode = Mode.PAUSED
	pause_ui.visible = true
	_set_captured(false)

func _resume_game() -> void:
	if mode != Mode.PAUSED:
		return
	mode = Mode.PLAYING
	pause_ui.visible = false
	_set_captured(not _auto_play)

func _set_captured(on: bool) -> void:
	_mouse_captured = on
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if on else Input.MOUSE_MODE_VISIBLE

func _save_partial_replay(tag: String) -> void:
	if not _state.is_empty() and mode != Mode.MENU and mode != Mode.SUMMARY and float(_state.get("time", 0.0)) >= 5.0:
		_replay.save_match(_state, ".playtest/replays", tag)

func _enter_wide_aim() -> bool:
	if _side != "regulator" or _state.is_empty():
		return false
	var reg := StationRules.regulator_of(_state)
	if str(reg.get("char_id", "")) != "wave_warden":
		return false
	var tier: int = int(reg.get("presence_tier", 0))
	if tier < 1:
		hud.push_event("烈波尚未解鎖：需達一階（1000 威壓，目前 %d）" % int(round(float(reg.get("presence", 0.0)))), true)
		_replay.log_input(_state, "R", "wide_aim_R", "rejected:tier_locked")
		return false
	if float(reg.get("zone_wave_cd", 0.0)) > 0.0:
		hud.push_event("烈波冷卻中（剩 %.1fs）" % float(reg.get("zone_wave_cd", 0.0)), true)
		_replay.log_input(_state, "R", "wide_aim_R", "rejected:cooldown")
		return false
	if reg["carrying_id"] != null:
		hud.push_event("攝縛押送中無法施放烈波", true)
		_replay.log_input(_state, "R", "wide_aim_R", "rejected:carrying")
		return false
	var tgts: Array = Roles.list_zone_wave_targets(_state, tier >= 2)
	_wide_targets = tgts
	_wide_idx = 0
	if not tgts.is_empty():
		for i in range(tgts.size()):
			if bool(tgts[i].get("active", false)):
				_wide_idx = i
				break
		_wide_cursor_pos = Vector2(float(tgts[_wide_idx]["x"]), float(tgts[_wide_idx]["y"]))
	else:
		_wide_cursor_pos = Vector2(clampf(float(reg["x"]), 1.5, float(StationRules.W) - 1.5), clampf(float(reg["y"]), 1.5, float(StationRules.H) - 1.5))
	_wide_aim_mode = true
	_mouse_down = false
	_set_captured(false) # 立即釋放滑鼠指標，全圖自由移動選擇烈波落點！
	_replay.log_input(_state, "R", "wide_aim_R", "ok:entered", {"targets": tgts.size()})
	_sync_wide_aim_ui()
	return true

func _exit_wide_aim(restore_capture: bool = true) -> void:
	_wide_aim_mode = false
	_wide_targets.clear()
	world.set_wide_aim_target("")
	world.set_wide_aim_pos(Vector2(-1.0, -1.0))
	hud.set_wide_aim_overlay(false)
	if restore_capture and mode == Mode.PLAYING and not _auto_play:
		_set_captured(true)

func _pick_wide_target_by_mouse(screen_pos: Vector2) -> bool:
	if cam == null or _wide_targets.is_empty():
		return false
	var gpos: Vector2 = cam.screen_to_ground_xz(screen_pos)
	if gpos.x < 0.0:
		return false
	# 烈波僅鎖定封印石／傳送陣：滑鼠自動吸附最近的可選機台！
	var best_i := _wide_idx
	var best_d := 9999.0
	for i in range(_wide_targets.size()):
		var t: Dictionary = _wide_targets[i]
		var d: float = gpos.distance_to(Vector2(float(t["x"]), float(t["y"])))
		if d < best_d:
			best_d = d
			best_i = i
	_wide_idx = best_i
	_wide_cursor_pos = Vector2(float(_wide_targets[_wide_idx]["x"]), float(_wide_targets[_wide_idx]["y"]))
	_sync_wide_aim_ui()
	return true

func _confirm_wide_aim_fire() -> void:
	if _wide_targets.is_empty():
		_exit_wide_aim(true)
		return
	var tgt: Dictionary = _wide_targets[clampi(_wide_idx, 0, _wide_targets.size() - 1)]
	_q_skill2 = true
	_q_skill2_target = str(tgt["id"])
	_q_skill2_pos = Vector2(-1.0, -1.0)
	_replay.log_input(_state, "R", "wide_aim_fire", "ok:queued", {"target": _q_skill2_target})
	_exit_wide_aim(true)

func _sync_wide_aim_ui() -> void:
	if not _wide_aim_mode or _wide_targets.is_empty():
		world.set_wide_aim_target("")
		world.set_wide_aim_pos(Vector2(-1.0, -1.0))
		hud.set_wide_aim_overlay(false)
		return
	var t: Dictionary = _wide_targets[clampi(_wide_idx, 0, _wide_targets.size() - 1)]
	_wide_cursor_pos = Vector2(float(t["x"]), float(t["y"]))
	world.set_wide_aim_pos(_wide_cursor_pos)
	world.set_wide_aim_target(str(t["id"]))
	var hit_label := "%s %s%s" % [str(t["id"]), str(t.get("label", "")), "【⚡解印中】" if bool(t.get("active", false)) else ""]
	hud.set_wide_aim_overlay(true, "【烈波鎖機施放】目標：%s\n滑鼠移向封印石或 Tab / 1-7 切換 → 左鍵點擊降下烈波（小圈 2.05 格・0.50s前搖＋0.55s預警）｜右鍵/Esc 取消" % hit_label)

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if _wide_aim_mode:
			if event.keycode == KEY_ESCAPE or event.keycode == KEY_Q or event.keycode == KEY_R:
				_replay.log_input(_state, "R", "wide_aim_cancel", "ok:cancelled")
				_exit_wide_aim(true)
				return
			elif event.keycode == KEY_TAB:
				if not _wide_targets.is_empty():
					_wide_idx = posmod(_wide_idx + 1, _wide_targets.size())
					var t_tab: Dictionary = _wide_targets[_wide_idx]
					_wide_cursor_pos = Vector2(float(t_tab["x"]), float(t_tab["y"]))
					_sync_wide_aim_ui()
				return
			elif event.keycode == KEY_E or event.keycode == KEY_SPACE or event.keycode == KEY_ENTER:
				_confirm_wide_aim_fire()
				return
			elif event.keycode >= KEY_1 and event.keycode <= KEY_9:
				var pick_i: int = int(event.keycode - KEY_1)
				if pick_i < _wide_targets.size():
					_wide_idx = pick_i
					var t_num: Dictionary = _wide_targets[_wide_idx]
					_wide_cursor_pos = Vector2(float(t_num["x"]), float(t_num["y"]))
					_sync_wide_aim_ui()
				return
		if event.keycode == KEY_ESCAPE or event.keycode == KEY_P:
			if mode == Mode.PLAYING:
				_pause_game()
			elif mode == Mode.PAUSED:
				_resume_game()
			return
	if mode == Mode.REPLAY and replay_ui != null and replay_ui.is_playing_view():
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
			_replay_rmb = event.pressed
		elif event is InputEventMouseMotion and _replay_rmb:
			cam.add_look(event.relative, 0.0032)
		return
	if mode != Mode.PLAYING or _auto_play:
		return
	if _wide_aim_mode:
		if event is InputEventMouseMotion:
			_pick_wide_target_by_mouse(event.position)
			return
		if event is InputEventMouseButton and event.pressed:
			if event.button_index == MOUSE_BUTTON_LEFT:
				_pick_wide_target_by_mouse(event.position)
				_confirm_wide_aim_fire()
			elif event.button_index == MOUSE_BUTTON_RIGHT:
				_replay.log_input(_state, "R", "wide_aim_cancel", "ok:cancelled")
				_exit_wide_aim(true)
			elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
				if not _wide_targets.is_empty():
					_wide_idx = posmod(_wide_idx - 1, _wide_targets.size())
					_wide_cursor_pos = Vector2(float(_wide_targets[_wide_idx]["x"]), float(_wide_targets[_wide_idx]["y"]))
					_sync_wide_aim_ui()
			elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				if not _wide_targets.is_empty():
					_wide_idx = posmod(_wide_idx + 1, _wide_targets.size())
					_wide_cursor_pos = Vector2(float(_wide_targets[_wide_idx]["x"]), float(_wide_targets[_wide_idx]["y"]))
					_sync_wide_aim_ui()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_Q or event.keycode == KEY_1:
			_q_skill1 = true
		elif event.keycode == KEY_R or event.keycode == KEY_2:
			# 波紋司按 R 開啟「全景滑鼠點選封印石」模式！其他角色直接觸發 skill2
			if _side == "regulator" and not _state.is_empty() and str(StationRules.regulator_of(_state).get("char_id", "")) == "wave_warden":
				_enter_wide_aim()
			else:
				_q_skill2 = true
		elif event.keycode == KEY_F or event.keycode == KEY_3:
			_q_skill3 = true
		elif event.keycode == KEY_V:
			_q_trait = true
		elif event.keycode == KEY_C:
			_q_talent = true
	if event is InputEventMouseMotion and _mouse_captured:
		cam.add_look(event.relative, 0.0028)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_mouse_down = event.pressed

func _process(delta: float) -> void:
	var dt := minf(delta, 0.05)
	if mode == Mode.MENU:
		_acc += dt
		while _acc >= STEP:
			_acc -= STEP
			StationBots.step_match(_state, _controllers, STEP)
		if _state["phase"] == "over":
			_state = StationRules.create_match({"seed": int(_state["seed"]) + 1})
			_controllers = StationBots.create_controllers("normal")
		cam.set_match_map(_state.get("match_map", {}))
		world.sync(_state, "spectator", dt, cam.yaw, "")
		world.tick_fx(dt)
		cam.flyover(dt)
		return

	if mode == Mode.REPLAY:
		if replay_ui != null and replay_ui.is_playing_view():
			var rst: Dictionary = replay_ui.step_playback(dt)
			if not rst.is_empty():
				var ct: String = replay_ui.get_cam_target()
				hud.visible = false
				hud.set_replay_minimap_visible(false)
				hud.set_replay_interactive(false, "")
				var viewer_mode := "spectator"
				var watch_hid := ""
				var robs: Dictionary
				if ct == "overview":
					robs = StationRules.observe_for_regulator(rst)
				elif ct == "R":
					viewer_mode = "regulator" if replay_ui.is_true_pov_fog() else "spectator"
					watch_hid = "R"
					robs = StationRules.observe_for_regulator(rst)
				else:
					viewer_mode = "survivor" if replay_ui.is_true_pov_fog() else "spectator"
					watch_hid = ct
					robs = StationRules.observe_for_survivor(rst, ct)
				cam.set_match_map(rst.get("match_map", {}))
				world.sync(rst, viewer_mode, dt, cam.yaw, watch_hid, robs)
				if replay_ui.consume_attack_trigger():
					world.on_regulator_attack(rst)
				for rev in replay_ui.consume_fired_events():
					_dispatch_event_fx(rev, rst, false)
				world.tick_fx(dt)
				if ct == "overview":
					cam.follow_director(replay_ui.get_cam_focus_world(TILE), true, dt)
				else:
					cam.follow_replay_pov(replay_ui.get_cam_focus_world(TILE), replay_ui.get_cam_facing(), dt, _replay_rmb)
				replay_ui.sync_broadcast_hud(rst)
		else:
			hud.visible = false
			hud.set_replay_interactive(false, "")
			cam.flyover(dt)
		return

	if mode != Mode.PLAYING:
		return

	if _hitstop_t > 0.0:
		_hitstop_t = maxf(0.0, _hitstop_t - dt)
		world.tick_fx(dt * 0.25)
		return

	_acc += dt * float(_fast)
	var steps := 0
	var max_steps := maxi(4, _fast * 4)
	while _acc >= STEP and steps < max_steps and _state["phase"] == "playing":
		_acc -= STEP
		steps += 1
		var prev_atk := int(_state["stats"]["attacks"])
		var prev_ev_sz: int = _state["events"].size()
		var inputs := {}
		var intents := {}
		if _auto_play:
			inputs["R"] = StationBots.step_regulator(_state, _controllers["R"])
			intents["R"] = str(_controllers["R"].get("intent", ""))
			for s in StationRules.survivor_list(_state):
				inputs[s["id"]] = StationBots.step_survivor(_state, s, _controllers[s["id"]])
				intents[s["id"]] = str(_controllers[s["id"]].get("intent", ""))
		else:
			if _side == "regulator":
				inputs["R"] = _human_input_regulator()
				intents["R"] = "human"
			else:
				inputs["R"] = StationBots.step_regulator(_state, _controllers["R"])
				intents["R"] = str(_controllers["R"].get("intent", ""))
			for s in StationRules.survivor_list(_state):
				if _side == "survivor" and s["id"] == "S1":
					inputs["S1"] = _human_input_survivor()
					intents["S1"] = "human"
				else:
					inputs[s["id"]] = StationBots.step_survivor(_state, s, _controllers[s["id"]])
					intents[s["id"]] = str(_controllers[s["id"]].get("intent", ""))
		StationRules.step(_state, inputs, STEP)
		# 真人技能輸入觸發核對：若按下 Q/R/F 卻完全無新事件產生，寫入黑盒子診斷紀錄
		if not _auto_play:
			var hid_chk := "R" if _side == "regulator" else "S1"
			var hinp: Dictionary = inputs.get(hid_chk, {})
			if bool(hinp.get("skill1", false)) or bool(hinp.get("skill2", false)) or bool(hinp.get("skill3", false)):
				var sname := "skill2" if bool(hinp.get("skill2", false)) else ("skill3" if bool(hinp.get("skill3", false)) else "skill1")
				var fired: bool = _state["events"].size() > prev_ev_sz
				var hp_chk := StationRules.get_player(_state, hid_chk)
				if fired:
					_replay.log_input(_state, hid_chk, sname, "ok:fired", {"target": str(hinp.get("skill2_target_id", ""))})
				else:
					_replay.log_input(_state, hid_chk, sname, "dropped:not_triggered", {
						"rec": snappedf(float(hp_chk.get("recovery", 0.0)), 0.05),
						"act": str(hp_chk["action"]["type"]) if hp_chk.get("action", null) is Dictionary else "",
						"tier": int(hp_chk.get("presence_tier", 0)),
						"qi": snappedf(float(hp_chk.get("qi", 0.0)), 0.1)
					})
		_replay.observe_tick(_state, inputs, STEP, intents)
		if int(_state["stats"]["attacks"]) > prev_atk:
			world.on_regulator_attack(_state)
		_flush_events()

	var hid := "R" if _side == "regulator" else "S1"
	var hp := StationRules.get_player(_state, hid)
	var obs := StationRules.observe_for_regulator(_state) if _side == "regulator" else StationRules.observe_for_survivor(_state, "S1")
	cam.set_match_map(_state.get("match_map", {}))
	world.sync(_state, _side, dt, cam.yaw, hid, obs)
	world.tick_fx(dt)
	if not hp.is_empty():
		if _wide_aim_mode:
			var reg_w := StationRules.regulator_of(_state)
			if float(reg_w.get("stun_t", 0.0)) > 0.0 or _state["phase"] != "playing":
				_exit_wide_aim()
			else:
				var pan_x := 0.0
				var pan_y := 0.0
				if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
					pan_x += 1.0
				if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
					pan_x -= 1.0
				if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
					pan_y += 1.0
				if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
					pan_y -= 1.0
				if absf(pan_x) > 0.01 or absf(pan_y) > 0.01:
					var pv := Vector2(pan_x, pan_y).normalized() * 24.0 * dt
					_wide_cursor_pos = Vector2(clampf(_wide_cursor_pos.x + pv.x, 1.5, float(StationRules.W) - 1.5), clampf(_wide_cursor_pos.y + pv.y, 1.5, float(StationRules.H) - 1.5))
					_sync_wide_aim_ui()
				cam.follow_wide_overview(Vector3(_wide_cursor_pos.x * TILE, 0.0, _wide_cursor_pos.y * TILE), dt * float(_fast))
		else:
			var hy: float = world.tw(float(hp["x"]), float(hp["y"])).y
			cam.follow(Vector3(float(hp["x"]) * TILE, hy, float(hp["y"]) * TILE), dt * float(_fast))
	hud.update_hud(_state, _side, hid, obs)

	if _state["phase"] == "over":
		mode = Mode.SUMMARY
		_set_captured(false)
		var saved: Dictionary = _replay.save_match(_state)
		_last_saved_json = str(saved.get("json_path", ""))
		var out_lbl: String = str(_state.get("outcome_label", ""))
		if out_lbl == "":
			out_lbl = "破陣方勝利" if _state["result"] == "surveyors" else ("裁決者勝利" if _state["result"] == "regulator" else "平局")
		var rep_note: String = ("\n戰報已存：.playtest/replays/%s.md" % str(saved.get("stem", ""))) if bool(saved.get("ok", false)) else ""
		_end_label.text = "%s\n撤離 %d・封逐 %d・封印石 %d/5・佈陣 %s\n用時 %.1f 秒%s" % [
			out_lbl, int(_state["escaped"]), int(_state["eliminated"]),
			int(_state["machines_done"]), str(_state.get("spawn_preset", "")),
			float(_state["time"]), rep_note
		]
		_end_overlay.visible = true
		if _quit_after > 0.0:
			print("[cli] over result=%s reason=%s time=%.1f machines=%d esc=%d elim=%d bo1=%s" % [
				str(_state["result"]), str(_state["reason"]), float(_state["time"]),
				int(_state["machines_done"]), int(_state["escaped"]), int(_state["eliminated"]), str(_bo1_enabled)
			])
			get_tree().quit(0)
		return
	if _quit_after > 0.0 and float(_state["time"]) >= _quit_after:
		print("[cli] over (cut) result=%s reason=%s time=%.1f machines=%d esc=%d elim=%d bo1=%s" % [
			str(_state.get("result", "")), str(_state.get("reason", "")), float(_state["time"]),
			int(_state["machines_done"]), int(_state["escaped"]), int(_state["eliminated"]), str(_bo1_enabled)
		])
		get_tree().quit(0)

func _flush_events() -> void:
	var evs: Array = _state["events"]
	while _ev_count < evs.size():
		var ev: Dictionary = evs[_ev_count]
		_ev_count += 1
		_dispatch_event_fx(ev, _state, true)

func _dispatch_event_fx(ev: Dictionary, st_ref: Dictionary, push_hud: bool) -> void:
	var k: String = str(ev["kind"])
	var big := k in ["terror_shock", "machine_done", "gates_powered", "gate_open", "chair", "chair_half", "rescue", "necro_rescue", "pallet_stun", "knight_stun", "struggle_escape", "attack_bounce", "escape", "eliminated", "presence_up", "bastion_block", "burst_detonate", "skill_gale_dash", "gale_dash_end", "skill_sage_link", "skill_sage_rhythm", "bo1_bans", "trait_blink", "trait_teleport_done", "talent_last_spark", "talent_oath_guard", "talent_phase_step"]
	if push_hud:
		hud.push_event(str(ev["text"]), big)
	if k == "skill_wave":
		world.on_wave_release()
	elif k == "hit" or k == "terror_shock" or k == "attack_miss" or k == "attack_bounce" or k == "oath_absorb":
		world.on_regulator_attack(st_ref)
	if ev.has("x") and ev.has("y"):
		var wpos := world.tw(float(ev["x"]), float(ev["y"]), 0.0)
		if k == "hit":
			world.spawn_particles(wpos + Vector3(0, 1.15, 0), Color("ff4d6d"), 22, 7.5, 0.34, 0.14)
			cam.add_shake(1.15)
			cam.add_punch(3.4)
			if push_hud: _hitstop_t = maxf(_hitstop_t, 0.060)
		elif k == "terror_shock":
			world.spawn_particles(wpos + Vector3(0, 1.25, 0), Color("facc15"), 32, 9.5, 0.44, 0.18)
			cam.add_punch(5.5)
			if push_hud: _hitstop_t = maxf(_hitstop_t, 0.088)
		elif k == "attack_bounce":
			world.spawn_particles(wpos + Vector3(0, 1.05, 0), Color("fef08a"), 26, 8.8, 0.36, 0.13)
			cam.add_shake(0.95)
			cam.add_punch(2.4)
			if push_hud: _hitstop_t = maxf(_hitstop_t, 0.052)
		elif k == "struggle_escape":
			world.spawn_particles(wpos + Vector3(0, 1.0, 0), Color("fb923c"), 26, 7.8, 0.45, 0.18)
			var av_st_r: ActorView = world.actors.get("R", null)
			if av_st_r != null and av_st_r.visible:
				av_st_r.play_oneshot("Hit_A", 0.9)
			cam.add_shake(1.65)
			cam.add_punch(4.4)
			if push_hud: _hitstop_t = maxf(_hitstop_t, 0.075)
		elif k == "burst_detonate":
			world.spawn_burst_explosion(wpos)
			cam.add_shake(2.2)
		elif k == "skill_stomp":
			world.spawn_stomp_wave(wpos)
			if ev.has("who"):
				var av_st: ActorView = world.actors.get(str(ev["who"]), null)
				if av_st != null and av_st.visible:
					av_st.play_stomp_anim()
			cam.add_shake(1.35)
		elif k == "trait_blink":
			var b_from := world.tw(float(ev["fx_x"]), float(ev["fx_y"]), 0.0) if (ev.has("fx_x") and ev.has("fx_y")) else wpos
			world.spawn_blink_fx(b_from, wpos)
			cam.add_shake(0.95)
		elif k == "trait_teleport_done":
			var t_from := world.tw(float(ev["fx_x"]), float(ev["fx_y"]), 0.0) if (ev.has("fx_x") and ev.has("fx_y")) else wpos
			world.spawn_teleport_fx(t_from, wpos)
			cam.add_shake(1.35)
		elif k == "trait_teleport_cast":
			if ev.has("fx_x") and ev.has("fx_y"):
				world.spawn_ring(world.tw(float(ev["fx_x"]), float(ev["fx_y"]), 0.25), Color("c084fc"), 0.8, 3.8, 0.50)
			world.spawn_ring(wpos + Vector3(0, 0.25, 0), Color("f43f5e"), 1.0, 4.6, 0.55)
		elif k == "talent_last_spark":
			world.spawn_ring(wpos + Vector3(0, 0.22, 0), Color("fde047"), 0.5, 3.6, 0.55)
		elif k == "talent_oath_guard":
			world.spawn_ring(wpos + Vector3(0, 0.22, 0), Color("60a5fa"), 0.5, 3.2, 0.50)
		elif k == "talent_phase_step":
			world.spawn_ring(wpos + Vector3(0, 0.20, 0), Color("34d399"), 0.4, 2.6, 0.32)
		elif k == "skill_gale_dash":
			world.spawn_ring(wpos + Vector3(0, 0.18, 0), Color("22d3ee"), 0.7, 3.4, 0.35)
		elif k == "gale_dash_end":
			world.spawn_ring(wpos + Vector3(0, 0.16, 0), Color("67e8f9"), 0.5, 2.2, 0.30)
		elif k == "skill_sage_link":
			world.spawn_ring(wpos + Vector3(0, 0.18, 0), Color("a78bfa"), 0.6, 2.8, 0.45)
		elif k == "skill_sage_rhythm":
			world.spawn_ring(wpos + Vector3(0, 0.16, 0), Color("fbbf24"), 0.5, 2.4, 0.40)
		elif k == "ascetic_infuse" or k == "ascetic_transfer":
			world.spawn_ring(wpos + Vector3(0, 0.18, 0), Color("f59e0b"), 0.5, 2.8, 0.45)
		elif k == "pallet_drop":
			cam.add_shake(0.6)
		elif k == "pallet_break":
			cam.add_shake(0.9)
		elif k == "skill_wave":
			var av_r: ActorView = world.actors.get("R", null)
			if av_r != null and av_r.visible:
				av_r.play_oneshot("1H_Melee_Attack_Slice_Diagonal", 1.7)
		if big:
			var col := Color("ff4d6d") if k in ["terror_shock", "chair", "chair_half", "eliminated", "burst_detonate"] else (Color("facc15") if k in ["pallet_stun", "knight_stun", "presence_up", "bastion_block", "bo1_bans", "talent_last_spark"] else (Color("22d3ee") if k in ["skill_gale_dash", "gale_dash_end", "talent_oath_guard"] else (Color("c4b5fd") if k in ["skill_sage_link", "skill_sage_rhythm", "trait_blink", "trait_teleport_done"] else Color("4ade80"))))
			world.spawn_float(str(ev["text"]), world.head_pos(float(ev["x"]), float(ev["y"])), col)
			if k in ["terror_shock", "pallet_stun", "knight_stun", "struggle_escape"]:
				cam.add_shake(1.8)

# 單席像素試玩：僅由受信任的本機啟動器呼叫，不對 worker 暴露節點或裁判狀態。
var _pixel_key := "."

func set_pixel_seat_key(key: String) -> bool:
	if not _pixel_seat_enabled():
		return false
	if key not in [".", "w", "a", "s", "d", "e", "q", "r"] and not (key == "f" and _side == "regulator"):
		_pixel_key = "."
		return false
	# 轉視角是每輪一次的操作，不是每個裁判 tick 按住的動作。
	if key == "q" or key == "r":
		cam.set_look(cam.yaw + deg_to_rad(12.0 if key == "q" else -12.0), cam.pitch)
		_pixel_key = "."
	else:
		_pixel_key = key
	return true

func _pixel_seat_enabled() -> bool:
	return str(_opt.get("pixel-seat", "")) == "1" and _side in ["survivor", "regulator"] and not _auto_play and str(_state.get("map_id", "")) == "town_v02"

func _move_vec_from_keys() -> Vector2:
	var ix := 0.0
	var iy := 0.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		ix += 1.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		ix -= 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		iy += 1.0
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		iy -= 1.0
	return _camera_relative_move(ix, iy)

func _camera_relative_move(ix: float, iy: float) -> Vector2:
	if absf(ix) < 0.01 and absf(iy) < 0.01:
		return Vector2.ZERO
	var fwd := cam.forward_xz()
	var rgt := cam.right_xz()
	var mv := fwd * (-iy) + rgt * ix
	return mv.normalized() if mv.length() > 0.01 else Vector2.ZERO

func _human_input_regulator() -> Dictionary:
	if _pixel_seat_enabled():
		var data := _pixel_movement_input()
		var forward := cam.forward_xz()
		data["aim"] = atan2(forward.y, forward.x)
		data["attack"] = _pixel_key == "f"
		return data
	if _wide_aim_mode:
		return {"move_x": 0.0, "move_y": 0.0}
	var mv := _move_vec_from_keys()
	var fwd := cam.forward_xz()
	var reg_h := StationRules.regulator_of(_state)
	var s1 := _q_skill1; var s2 := false; var s3 := _q_skill3
	var tr_q := _q_trait
	var s2_tid := ""
	var s2_pos: Variant = null
	_q_skill1 = false; _q_skill3 = false; _q_trait = false
	# 若剛從廣角選完點位點下左鍵、但收勢硬直還剩零點幾秒 → 保留預約直到硬直結束瞬間自動發出！
	if _q_skill2:
		if float(reg_h.get("recovery", 0.0)) <= 0.0 and reg_h.get("action", null) == null and reg_h.get("carrying_id", null) == null:
			s2 = true
			s2_tid = _q_skill2_target
			if _q_skill2_pos.x >= 0.0:
				s2_pos = _q_skill2_pos
			_q_skill2 = false
			_q_skill2_target = ""
			_q_skill2_pos = Vector2(-1.0, -1.0)
	return {
		"move_x": mv.x,
		"move_y": mv.y,
		"aim": atan2(fwd.y, fwd.x),
		"attack": _mouse_down or Input.is_key_pressed(KEY_J) or Input.is_key_pressed(KEY_SPACE),
		"interact": Input.is_key_pressed(KEY_E),
		"skill1": s1,
		"skill2": s2,
		"skill2_target_id": s2_tid,
		"skill2_target_pos": s2_pos,
		"skill3": s3,
		"trait": tr_q
	}

func _pixel_movement_input() -> Dictionary:
	var x := float(int(_pixel_key == "d") - int(_pixel_key == "a"))
	var y := float(int(_pixel_key == "s") - int(_pixel_key == "w"))
	var move := _camera_relative_move(x, y)
	return {"move_x": move.x, "move_y": move.y, "interact": _pixel_key == "e"}

func _human_input_survivor() -> Dictionary:
	if _pixel_seat_enabled():
		return _pixel_movement_input()
	var mv := _move_vec_from_keys()
	var s1 := _q_skill1; var s2 := _q_skill2; var s3 := _q_skill3; var tal_q := _q_talent
	_q_skill1 = false; _q_skill2 = false; _q_skill3 = false; _q_talent = false
	return {
		"move_x": mv.x,
		"move_y": mv.y,
		"interact": Input.is_key_pressed(KEY_E),
		"skill1": s1,
		"skill2": s2,
		"skill3": s3,
		"talent": tal_q
	}
