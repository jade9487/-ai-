extends SceneTree
## 隔離式技能動畫截圖驗證腳本（停掉所有 Bot，單獨擺拍確認波紋司／騎士／賢者／活屍特效與判定一致）
## 執行：godot --path work/station3d -s res://scripts/capture_fx_shots.gd

const WorldScript = preload("res://scripts/world.gd")
const STEP := 1.0 / 60.0

var _phase := 0
var _frames := 0
var _world: Node3D
var _cam: Camera3D
var _state := {}
var _out_dir := ""

func _init() -> void:
	_out_dir = ProjectSettings.globalize_path("res://.playtest/fx_shots")
	DirAccess.make_dir_recursive_absolute(_out_dir)
	var root := get_root()
	root.size = Vector2i(1280, 720)
	_world = WorldScript.new()
	root.add_child(_world)
	_world.build()
	_cam = Camera3D.new()
	_cam.fov = 52.0
	_cam.current = true
	root.add_child(_cam)
	_setup_shot(0)

func _setup_shot(idx: int) -> void:
	_frames = 0
	if idx == 0:
		_state = StationRules.create_match({"seed": 301, "hunter_role": "wave_warden", "survivor_roles": ["base_runner", "base_runner", "base_runner", "base_runner"]})
		var r := StationRules.get_player(_state, "R")
		var s1 := StationRules.get_player(_state, "S1")
		r["x"] = 22.0; r["y"] = 24.5; r["facing"] = 0.0; r["qi"] = 3.0
		s1["x"] = 25.0; s1["y"] = 24.5
		_state["projectiles"].append({
			"kind": "wave", "level": 3,
			"x": 23.6, "y": 24.5, "vx": 13.0, "vy": 0.0, "aim": 0.0,
			"dist_left": 2.6, "hit_r": 0.36, "hit_ids": []
		})
		_world.sync(_state, "spectator", STEP, 0.0, "R")
		var cpos: Vector3 = _world.tw(23.8, 24.5, 0.8)
		_cam.look_at_from_position(cpos + Vector3(0.0, 9.5, 11.0), cpos, Vector3.UP)
	elif idx == 1:
		_state = StationRules.create_match({"seed": 302, "hunter_role": "cerberus", "survivor_roles": ["knight", "base_runner", "base_runner", "base_runner"]})
		var r := StationRules.get_player(_state, "R")
		var s1 := StationRules.get_player(_state, "S1")
		s1["x"] = 22.5; s1["y"] = 24.5; s1["facing"] = 0.0
		s1["shield_t"] = 2.0; s1["slash_fx_t"] = 0.28; s1["slash_aim"] = 0.0
		r["x"] = 25.0; r["y"] = 24.5; r["facing"] = 0.0 # 背對騎士
		_world.sync(_state, "spectator", STEP, 0.0, "S1")
		var cpos: Vector3 = _world.tw(23.7, 24.5, 0.8)
		_cam.look_at_from_position(cpos + Vector3(0.5, 8.5, 10.5), cpos, Vector3.UP)
	elif idx == 2:
		_state = StationRules.create_match({"seed": 303, "hunter_role": "cerberus", "survivor_roles": ["sage", "revenant", "base_runner", "base_runner"]})
		var r := StationRules.get_player(_state, "R")
		var s1 := StationRules.get_player(_state, "S1")
		var s2 := StationRules.get_player(_state, "S2")
		r["x"] = 24.0; r["y"] = 24.5; r["sage_slow_t"] = 2.0
		s1["x"] = 21.5; s1["y"] = 24.5
		s2["x"] = 26.2; s2["y"] = 24.5; s2["state"] = "downed"; s2["burrowed"] = true
		_world.sync(_state, "spectator", STEP, 0.0, "R")
		var cpos: Vector3 = _world.tw(24.0, 24.5, 0.8)
		_cam.look_at_from_position(cpos + Vector3(0.0, 9.0, 11.5), cpos, Vector3.UP)

func _process(delta: float) -> bool:
	_frames += 1
	_world.sync(_state, "spectator", delta, 0.0, "R")
	if _frames >= 8:
		var names := ["fx_wave_lv3_hitbox.png", "fx_knight_shield_slash.png", "fx_sage_slow_and_burrow.png"]
		var img := get_root().get_texture().get_image()
		var out_p := _out_dir.path_join(names[_phase])
		img.save_png(out_p)
		print("[SHOT] saved ", out_p)
		_phase += 1
		if _phase >= names.size():
			quit(0)
			return true
		_setup_shot(_phase)
	return false
