extends SceneTree
## 執行：Godot --path work/station3d -s res://scripts/town_preview.gd
## WASD／方向鍵移動；Tab 切換俯視與肩後；Esc 離開。

const TownLayout := preload("res://scripts/town_layout.gd")
const TILE := 3.6
const W := TownLayout.WIDTH
const H := TownLayout.HEIGHT
const MAP_DIR := "res://assets/maps/town_v01/"

var _layout := TownLayout.new()
var _scene := Node3D.new()
var _camera := Camera3D.new()
var _marker := Node3D.new()
var _overview := true
var _dense_cells: Dictionary = {}
var _tab_held := false
var _player := Vector2.ZERO
var _facing := Vector2(0, -1)
var _ground_view: Environment
var _overview_view: Environment

func _initialize() -> void:
	_start.call_deferred()

func _start() -> void:
	if _layout.load_layout() != OK:
		push_error("無法載入 84×63 小鎮格網")
		_abort_start()
		return
	var dense := "--dense-town" in OS.get_cmdline_user_args()
	if dense and not _load_dense_cover():
		push_error("無法載入小鎮 v02 遮擋配置")
		_abort_start()
		return
	root.add_child(_scene)
	_build_ground()
	if dense:
		_build_dense_cover()
	if not _build_occluders():
		_abort_start()
		return
	_build_landmarks()
	_build_match_overlay()
	_setup_camera()
	var spawn: Array = _layout.points("破陣者出生")[0]
	_player = Vector2(float(spawn[0]) + 0.5, float(spawn[1]) + 0.5)
	_scene.add_child(_marker)
	_box(_marker, Vector3(0, 0.95, 0), Vector3(0.70, 1.9, 0.67), _material(Color("f4cd75")))
	_update_camera()
	print("TOWN_PREVIEW_READY ", W, "x", H)
	if "--verify-town" in OS.get_cmdline_user_args():
		var blocked := not _can_move(Vector2(20.5, 16.5)) and not _can_move(Vector2(8.5, 25.5))
		var passable := _can_move(_player) and _can_move(Vector2(41.5, 29.5))
		var overlay_ok := _layout.chairs().size() == 14 and _layout.turns().size() == 8 and _layout.stone_wall_cells().size() == 16
		for turn: Dictionary in _layout.turns():
			var cell := Vector2i(int(turn["cell"][0]), int(turn["cell"][1]))
			overlay_ok = overlay_ok and not _can_move(Vector2(cell) + Vector2(0.5, 0.5)) and not _layout.blocks_sight(cell)
		var density_ok := (not _dense_cells.is_empty()) == dense
		for cell: Vector2i in _dense_cells:
			density_ok = density_ok and not _can_move(Vector2(cell) + Vector2(0.5, 0.5))
		for turn: Dictionary in _layout.turns():
			for pt: Array in turn["approaches"]:
				density_ok = density_ok and _can_move(Vector2(float(pt[0]) + 0.5, float(pt[1]) + 0.5))
		var ok := blocked and passable and overlay_ok and density_ok
		print("TOWN_DENSITY_CELLS ", _dense_cells.size())
		print("TOWN_PREVIEW_CHECK ", "PASS" if ok else "FAIL")
		quit(0 if ok else 1)

func _abort_start() -> void:
	# 啟動尚未完成時，這些節點可能還沒有交給場景樹管理。
	for node: Node in [_marker, _camera, _scene]:
		if node.get_parent() == null:
			node.free()
	quit(1)

func _material(color: Color, beacon: bool = false) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.93
	if beacon:
		mat.emission_enabled = true
		mat.emission = color
		mat.emission_energy_multiplier = 1.2
		mat.disable_fog = true
	return mat

func _box(parent: Node3D, pos: Vector3, size: Vector3, mat: Material) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var item := MeshInstance3D.new()
	item.mesh = mesh
	item.material_override = mat
	item.position = pos
	parent.add_child(item)

func _build_ground() -> void:
	_box(_scene, Vector3(W * TILE / 2.0, -0.27, H * TILE / 2.0), Vector3(W * TILE, 0.54, H * TILE), _material(Color("343d36")))
	var pavement := SurfaceTool.new()
	pavement.begin(Mesh.PRIMITIVE_TRIANGLES)
	for y in range(H):
		var x := 0
		while x < W:
			if not _layout.is_stone_road(Vector2i(x, y)):
				x += 1
				continue
			var start := x
			while x < W and _layout.is_stone_road(Vector2i(x, y)):
				x += 1
			var a := Vector3(start * TILE, 0.035, y * TILE)
			var b := Vector3(x * TILE, 0.035, y * TILE)
			var c := Vector3(x * TILE, 0.035, (y + 1) * TILE)
			var d := Vector3(start * TILE, 0.035, (y + 1) * TILE)
			for vertex: Vector3 in [a, b, c, a, c, d]:
				pavement.set_normal(Vector3.UP)
				pavement.add_vertex(vertex)
	var road := MeshInstance3D.new()
	road.mesh = pavement.commit()
	var stone := ShaderMaterial.new()
	stone.shader = preload("res://assets/maps/town_v01/stone_road.gdshader")
	road.material_override = stone
	road.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_scene.add_child(road)
	var border := _material(Color("283039"))
	for y: float in [0.5, H - 0.5]:
		_box(_scene, Vector3(W * TILE / 2.0, 1.9, y * TILE), Vector3(W * TILE, 3.8, TILE), border)
	for x: float in [0.5, W - 0.5]:
		_box(_scene, Vector3(x * TILE, 1.9, H * TILE / 2.0), Vector3(TILE, 3.8, (H - 2) * TILE), border)

func _build_occluders() -> bool:
	var cottage := load(MAP_DIR + "town_cottage_occluder_v01.glb") as PackedScene
	var granite := load(MAP_DIR + "granite_occluder_v01.glb") as PackedScene
	if cottage == null or granite == null:
		push_error("小屋或巨石尚未匯入；先用 Godot 編輯器開啟專案並完成匯入")
		return false
	for item: Dictionary in _layout.occluders():
		var model := (cottage if item["kind"] == "cottage" else granite).instantiate() as Node3D
		model.position = Vector3((float(item["x"]) + float(item["w"]) * 0.5) * TILE, 0.0, (float(item["y"]) + float(item["h"]) * 0.5) * TILE)
		_scene.add_child(model)
	return true

func _build_landmarks() -> void:
	for kind: String in ["封印石", "出口"]:
		var beacon := _material(Color("42e4ff") if kind == "封印石" else Color("69f39c"), true)
		for pt: Array in _layout.points(kind):
			var pos := Vector3((float(pt[0]) + 0.5) * TILE, 1.5, (float(pt[1]) + 0.5) * TILE)
			_box(_scene, pos, Vector3(0.75, 2.6, 0.75), beacon)

func _build_match_overlay() -> void:
	var wall := _material(Color("586470"))
	var wood := _material(Color("a46a37"))
	var metal := _material(Color("567989"))
	var spike := _material(Color("8e4954"))
	for cell: Vector2i in _layout.stone_wall_cells():
		_box(_scene, Vector3((cell.x + 0.5) * TILE, 1.65, (cell.y + 0.5) * TILE), Vector3(TILE, 3.3, TILE), wall)
	for turn: Dictionary in _layout.turns():
		var pt: Array = turn["cell"]
		var root_node := Node3D.new()
		root_node.position = Vector3((float(pt[0]) + 0.5) * TILE, 0.03, (float(pt[1]) + 0.5) * TILE)
		if turn["travel_axis"] == "ew":
			root_node.rotation.y = PI * 0.5
		_scene.add_child(root_node)
		if turn["kind"] == "pallet":
			_box(root_node, Vector3(0, 0.37, 0), Vector3(TILE, 0.54, 0.46), wood)
		else:
			_box(root_node, Vector3(0, 0.53, 0), Vector3(TILE, 1.06, 0.40), wall)
			_box(root_node, Vector3(0, 2.55, 0), Vector3(TILE, 0.22, 0.40), metal)
	for chair: Dictionary in _layout.chairs():
		var pt: Array = chair["cell"]
		var pos := Vector3((float(pt[0]) + 0.5) * TILE, 0, (float(pt[1]) + 0.5) * TILE)
		_box(_scene, pos + Vector3.UP * 0.16, Vector3(0.88, 0.32, 0.88), wall)
		_box(_scene, pos + Vector3.UP * 0.91, Vector3(0.30, 1.5, 0.30), spike)

func _setup_camera() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-58, -28, 0)
	sun.light_energy = 1.0
	sun.shadow_enabled = true
	_scene.add_child(sun)
	_ground_view = Environment.new()
	_ground_view.background_mode = Environment.BG_COLOR
	_ground_view.background_color = Color("1b2634")
	_ground_view.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_ground_view.ambient_light_color = Color("bdc7d3")
	_ground_view.ambient_light_energy = 0.66
	_ground_view.fog_enabled = true
	_ground_view.fog_mode = Environment.FOG_MODE_DEPTH
	_ground_view.fog_light_color = Color("29384a")
	_ground_view.fog_depth_begin = 16.0
	_ground_view.fog_depth_end = 76.0
	_overview_view = _ground_view.duplicate() as Environment
	_overview_view.fog_enabled = false
	_scene.add_child(_camera)
	_camera.far = 800.0
	_camera.make_current()

func _load_dense_cover() -> bool:
	_dense_cells = _layout.dense_occluder_cells()
	return not _dense_cells.is_empty()

func _build_dense_cover() -> void:
	# 同一批格子生成畫面與阻擋；相機也沿用 _can_move 避開新牆。
	var wall := _material(Color("67707b"))
	for cell: Vector2i in _dense_cells:
		_box(_scene, Vector3((cell.x + 0.5) * TILE, 1.65, (cell.y + 0.5) * TILE), Vector3(TILE, 3.3, TILE), wall)

func _can_move(p: Vector2) -> bool:
	for off: Vector2 in [Vector2(-0.23, -0.23), Vector2(0.23, -0.23), Vector2(-0.23, 0.23), Vector2(0.23, 0.23)]:
		var sample := (p + off).floor()
		if _dense_cells.has(Vector2i(sample)) or _layout.blocks_movement(Vector2i(sample)):
			return false
	return true

func _pressed(primary: Key, alternate: Key) -> bool:
	return Input.is_physical_key_pressed(primary) or Input.is_physical_key_pressed(alternate)

func _process(delta: float) -> bool:
	if not is_instance_valid(_camera) or not _camera.is_inside_tree():
		return false
	if Input.is_physical_key_pressed(KEY_ESCAPE):
		quit()
	var tab := Input.is_physical_key_pressed(KEY_TAB)
	if tab and not _tab_held:
		_overview = not _overview
	_tab_held = tab
	var dir := Vector2(
		int(_pressed(KEY_D, KEY_RIGHT)) - int(_pressed(KEY_A, KEY_LEFT)),
		int(_pressed(KEY_S, KEY_DOWN)) - int(_pressed(KEY_W, KEY_UP))
	).normalized()
	if dir != Vector2.ZERO:
		_facing = dir
		var step := dir * 2.32 * minf(delta, 0.05)
		var x := _player + Vector2(step.x, 0)
		if _can_move(x):
			_player = x
		var y := _player + Vector2(0, step.y)
		if _can_move(y):
			_player = y
	_update_camera()
	return false

func _update_camera() -> void:
	_marker.position = Vector3(_player.x * TILE, 0.035, _player.y * TILE)
	if _overview:
		_camera.environment = _overview_view
		_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
		var size := root.get_visible_rect().size
		_camera.size = maxf(H * TILE, W * TILE / maxf(0.1, size.x / maxf(size.y, 1.0))) * 1.12
		var center := Vector3(W * TILE / 2.0, 0, H * TILE / 2.0)
		_camera.look_at_from_position(center + Vector3(0, 350, 0), center, Vector3.FORWARD)
	else:
		_camera.environment = _ground_view
		_camera.projection = Camera3D.PROJECTION_PERSPECTIVE
		_camera.fov = 68.0
		var front := Vector3(_facing.x, 0, _facing.y)
		var target := _marker.position + Vector3.UP * 1.7
		var follow_distance := 5.6
		for i in range(1, 12):
			var distance := float(i) * 0.5
			if not _can_move(_player - _facing * distance / TILE):
				follow_distance = maxf(0.35, distance - 0.5)
				break
		_camera.look_at_from_position(target - front * follow_distance + Vector3.UP * 1.4, target + front * 2.0)
