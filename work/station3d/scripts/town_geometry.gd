extends Node3D
## 小鎮靜態幾何。使用與裁判相同的座標原點；動態互動物件由 World 建立。

const Layout := preload("res://scripts/town_layout.gd")
const RoadShader := preload("res://assets/maps/town_v01/stone_road.gdshader")
const MAP_DIR := "res://assets/maps/town_v01/"

func populate(tile: float, dense_cells: Dictionary = {}) -> Error:
	if tile <= 0.0 or get_child_count() != 0:
		return ERR_INVALID_PARAMETER
	var layout := Layout.new()
	var err := layout.load_layout()
	if err != OK:
		return err
	var cottage := load(MAP_DIR + "town_cottage_occluder_v01.glb") as PackedScene
	var granite := load(MAP_DIR + "granite_occluder_v01.glb") as PackedScene
	if cottage == null or granite == null:
		return ERR_CANT_OPEN
	var w := float(Layout.WIDTH)
	var h := float(Layout.HEIGHT)
	var soil := _material(Color("343d36"))
	var border := _material(Color("283039"))
	var flank := _material(Color("586470"))
	_box("Ground", Vector3(w * tile * 0.5, -0.27, h * tile * 0.5), Vector3(w * tile, 0.54, h * tile), soil)
	_build_pavement(layout, tile)
	_build_dense_cover(dense_cells, tile)
	for y: float in [0.5, h - 0.5]:
		_box("BorderNS", Vector3(w * tile * 0.5, 1.9, y * tile), Vector3(w * tile, 3.8, tile), border)
	for x: float in [0.5, w - 0.5]:
		_box("BorderEW", Vector3(x * tile, 1.9, h * tile * 0.5), Vector3(tile, 3.8, (h - 2.0) * tile), border)
	for cell: Vector2i in layout.stone_wall_cells():
		_box("StoneFlank", Vector3((cell.x + 0.5) * tile, 1.65, (cell.y + 0.5) * tile), Vector3(tile, 3.3, tile), flank)
	var scenery := Node3D.new()
	scenery.name = "TownOccluders"
	add_child(scenery)
	for item: Dictionary in layout.occluders():
		var model := (cottage if item["kind"] == "cottage" else granite).instantiate() as Node3D
		if model == null:
			return ERR_INVALID_DATA
		model.position = Vector3((float(item["x"]) + float(item["w"]) * 0.5) * tile, 0.0, (float(item["y"]) + float(item["h"]) * 0.5) * tile)
		if item["kind"] == "granite":
			# 只調整材質，不改模型尺寸或裁判的阻擋格。
			_highlight_granite(model, _material(Color("a0a9ae")), _material(Color("707c83")))
		scenery.add_child(model, true)
	return OK

func _highlight_granite(node: Node, upper: Material, lower: Material) -> void:
	if node is MeshInstance3D and node.mesh != null:
		var material := upper if node.mesh.get_aabb().size.y >= 3.0 else lower
		node.material_override = material
	for child in node.get_children():
		_highlight_granite(child, upper, lower)

# 將同一列連續遮擋格合成單一牆段；不跨越缺口，保持和裁判一格不差。
func _build_dense_cover(cells: Dictionary, tile: float) -> void:
	if cells.is_empty():
		return
	var cover := Node3D.new()
	cover.name = "DenseCover"
	add_child(cover)
	var material := _material(Color("67707b"))
	for y in range(Layout.HEIGHT):
		var x := 0
		while x < Layout.WIDTH:
			if not cells.has(Vector2i(x, y)):
				x += 1
				continue
			var start := x
			while x < Layout.WIDTH and cells.has(Vector2i(x, y)):
				x += 1
			var mesh := BoxMesh.new()
			mesh.size = Vector3((x - start) * tile, 3.3, tile)
			var wall := MeshInstance3D.new()
			wall.mesh = mesh
			wall.material_override = material
			wall.position = Vector3((start + x) * 0.5 * tile, 1.65, (y + 0.5) * tile)
			cover.add_child(wall)

func _build_pavement(layout: Layout, tile: float) -> void:
	var pavement := SurfaceTool.new()
	pavement.begin(Mesh.PRIMITIVE_TRIANGLES)
	for y in range(Layout.HEIGHT):
		var x := 0
		while x < Layout.WIDTH:
			if not layout.is_stone_road(Vector2i(x, y)):
				x += 1
				continue
			var start := x
			while x < Layout.WIDTH and layout.is_stone_road(Vector2i(x, y)):
				x += 1
			var a := Vector3(start * tile, 0.035, y * tile)
			var b := Vector3(x * tile, 0.035, y * tile)
			var c := Vector3(x * tile, 0.035, (y + 1) * tile)
			var d := Vector3(start * tile, 0.035, (y + 1) * tile)
			for vertex: Vector3 in [a, b, c, a, c, d]:
				pavement.set_normal(Vector3.UP)
				pavement.add_vertex(vertex)
	var road := MeshInstance3D.new()
	road.name = "StoneRoad"
	road.mesh = pavement.commit()
	var mat := ShaderMaterial.new()
	mat.shader = RoadShader
	road.material_override = mat
	road.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(road)

func _material(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.93
	return mat

func _box(label: String, pos: Vector3, size: Vector3, mat: Material) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var item := MeshInstance3D.new()
	item.name = label
	item.mesh = mesh
	item.material_override = mat
	item.position = pos
	add_child(item, true)
