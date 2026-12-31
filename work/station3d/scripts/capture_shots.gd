extends Node3D
## Captures Gate-to-Midfield Hunter POV (FOV 62 + 28m->92m depth fog) + Towering Hunter vs Survivor scale comparison.

## 舊版 v0.1 單張截圖腳本（僅供參考）；正式視覺自檢截圖放 `work/station3d/.playtest/shots/`。
const OUT_DIR := "res://.playtest/shots"

var _world: World
var _cam: Camera3D
var _state: Dictionary
var _idx := 0
var _wait := 5

func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	StationRules.ensure_map()
	_state = StationRules.create_match({"seed": 42, "hunter_role": "wave_warden", "survivor_roles": ["revenant", "rockwall_guardian", "knight", "base_runner"]})
	var reg := StationRules.regulator_of(_state)
	reg["x"] = 33.5; reg["y"] = 4.5; reg["facing"] = PI * 0.5
	var s1 := StationRules.get_player(_state, "S1")
	s1["x"] = 32.0; s1["y"] = 8.2; s1["facing"] = -PI * 0.5
	_world = World.new()
	add_child(_world)
	_cam = Camera3D.new()
	_cam.fov = 62.0
	_cam.far = 360.0
	add_child(_cam)
	_cam.current = true
	_apply_shot(0)

func _apply_shot(i: int) -> void:
	_world.sync(_state, "regulator", 0.016, 0.0, "R", {})
	if i == 0:
		# Standing at North Gate looking South toward mid-field at TILE=3.0m with towering 5.4m walls & 26m landmarks + DOF!
		_cam.look_at_from_position(Vector3(33.5 * 3.0 + 0.9, 3.8, 2.2 * 3.0), Vector3(33.5 * 3.0, 2.4, 24.0 * 3.0), Vector3.UP)

func _process(_delta: float) -> void:
	_wait -= 1
	if _wait > 0:
		return
	var img := get_viewport().get_texture().get_image()
	var path: String = OUT_DIR + "/01_gate_to_midfield_pov.png"
	img.save_png(path)
	print("SAVED:", path)
	get_tree().quit(0)
