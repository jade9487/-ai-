extends RefCounted
## 84×63 小鎮原型。供 Godot 預覽與後續裁判整合共用；不會改動正式對局。

const DATA_PATH := "res://assets/maps/town_v01/town_layout_84x63_v01.json"
const OVERLAY_PATH := "res://assets/maps/town_v01/town_match_overlay_v01.json"
const WIDTH := 84
const HEIGHT := 63
const BLOCKING := "#hr"

var _rows: PackedStringArray
var _occluders: Array
var _points: Dictionary
var _overlay_cells: Dictionary
var _turns: Array
var _chairs: Array

func load_layout() -> Error:
	var parser := JSON.new()
	var err := parser.parse(FileAccess.get_file_as_string(DATA_PATH))
	if err != OK or not parser.data is Dictionary:
		return ERR_FILE_CORRUPT
	var doc: Dictionary = parser.data
	if doc.get("width") != WIDTH or doc.get("height") != HEIGHT:
		return ERR_FILE_CORRUPT
	var rows: Array = doc.get("rows", [])
	if rows.size() != HEIGHT:
		return ERR_FILE_CORRUPT
	for row in rows:
		if not row is String or row.length() != WIDTH:
			return ERR_FILE_CORRUPT
		for c in row:
			if not ".s#hr".contains(c):
				return ERR_FILE_CORRUPT
	var overlay: Variant = JSON.parse_string(FileAccess.get_file_as_string(OVERLAY_PATH))
	if not overlay is Dictionary or overlay.get("width") != WIDTH or overlay.get("height") != HEIGHT:
		return ERR_FILE_CORRUPT
	for key: String in ["stone_wall_cells", "turns", "chairs"]:
		if not overlay.get(key) is Array:
			return ERR_FILE_CORRUPT
	var cells: Dictionary = {}
	for pt: Array in overlay["stone_wall_cells"]:
		if not _open_overlay_cell(pt, rows, cells):
			return ERR_FILE_CORRUPT
		cells[Vector2i(int(pt[0]), int(pt[1]))] = "#"
	for turn: Dictionary in overlay["turns"]:
		var pt: Array = turn.get("cell", [])
		if not _open_overlay_cell(pt, rows, cells) or turn.get("kind") not in ["pallet", "window"] or turn.get("travel_axis") not in ["ew", "ns"]:
			return ERR_FILE_CORRUPT
		cells[Vector2i(int(pt[0]), int(pt[1]))] = "P" if turn["kind"] == "pallet" else "W"
	for chair: Dictionary in overlay["chairs"]:
		var pt: Array = chair.get("cell", [])
		if not _open_overlay_cell(pt, rows, cells):
			return ERR_FILE_CORRUPT
		cells[Vector2i(int(pt[0]), int(pt[1]))] = "C"
	_rows = PackedStringArray(rows)
	_overlay_cells = cells
	_turns = overlay["turns"]
	_chairs = overlay["chairs"]
	_occluders = doc["occluders"]
	_points = doc["points"]
	return OK

func _open_overlay_cell(pt: Array, rows: Array, cells: Dictionary) -> bool:
	if pt.size() != 2:
		return false
	var c := Vector2i(int(pt[0]), int(pt[1]))
	return c.x > 0 and c.y > 0 and c.x < WIDTH - 1 and c.y < HEIGHT - 1 and not cells.has(c) and rows[c.y][c.x] in [".", "s"]

func tile_at(cell: Vector2i) -> String:
	if _rows.is_empty() or cell.x < 0 or cell.y < 0 or cell.x >= WIDTH or cell.y >= HEIGHT:
		return "#"
	return _rows[cell.y].substr(cell.x, 1)

func blocks_movement(cell: Vector2i) -> bool:
	return (BLOCKING + "PW").contains(str(_overlay_cells.get(cell, tile_at(cell))))

func blocks_sight(cell: Vector2i) -> bool:
	return BLOCKING.contains(str(_overlay_cells.get(cell, tile_at(cell))))

func is_stone_road(cell: Vector2i) -> bool:
	return tile_at(cell) == "s"

func occluders() -> Array:
	return _occluders.duplicate(true)

func stone_wall_cells() -> Array:
	return _overlay_cells.keys().filter(func(c: Vector2i) -> bool: return _overlay_cells[c] == "#")

func turns() -> Array:
	return _turns.duplicate(true)

func chairs() -> Array:
	return _chairs.duplicate(true)

func points(kind: String) -> Array:
	var values: Array = _points.get(kind, [])
	return values.duplicate(true)

## 每場對局可持有獨立資料；不更動 StationRules 的舊圖全域索引。
## full_occluders 另行存放：舊圖 '#' 的碰撞邏輯預設可能只擋薄牆。
func match_map(dense: bool = false) -> Dictionary:
	if _rows.is_empty():
		return {}
	var rows: Array[String] = []
	var full_occluders: Dictionary = {}
	var camera_cover_heights: Dictionary = {}
	var machines := _numbered_defs(points("封印石"), "M", "封印石")
	var gates := _numbered_defs(points("出口"), "G", "出口")
	var chairs_out: Array[Dictionary] = []
	var pallets: Array[Dictionary] = []
	var windows: Array[Dictionary] = []
	var map_cells := _overlay_cells.duplicate()
	var dense_cells: Dictionary = {}
	if dense:
		dense_cells = dense_occluder_cells()
		if dense_cells.is_empty():
			return {}
		for cell: Vector2i in dense_cells:
			map_cells[cell] = "#"
	for d: Dictionary in machines:
		map_cells[Vector2i(d["tx"], d["ty"])] = "M"
	for d: Dictionary in gates:
		map_cells[Vector2i(d["tx"], d["ty"])] = "G"
	for item: Dictionary in _chairs:
		var d := _point_def(str(item["id"]), item["cell"])
		d["basement"] = false
		chairs_out.append(d)
	for item: Dictionary in _turns:
		var d := _point_def(str(item["id"]), item["cell"])
		# 舊裁判 orient 記的是兩側牆的連線方向，而不是穿越方向。
		d["orient"] = "ns" if item["travel_axis"] == "ew" else "ew"
		if item["kind"] == "pallet":
			d["tier"] = "mindgame"
			pallets.append(d)
		else:
			windows.append(d)
	for y in range(HEIGHT):
		var row := ""
		for x in range(WIDTH):
			var cell := Vector2i(x, y)
			var base := tile_at(cell)
			var glyph: String = map_cells.get(cell, base)
			if glyph in ["#", "h", "r"]:
				full_occluders[cell] = true
				# 小屋與巨石採 GLB 最高點的保守整格包絡；不是逐三角形判定。
				var edge := x == 0 or y == 0 or x == WIDTH - 1 or y == HEIGHT - 1
				var cover_height := 3.8 if edge else 3.3
				if base == "h":
					cover_height = 5.715
				elif base == "r":
					cover_height = 4.45
				camera_cover_heights[cell] = cover_height
				glyph = "#"
			elif glyph == "s":
				glyph = "."
			row += glyph
		rows.append(row)
	var runners: Array[Vector2] = []
	for pt: Array in points("破陣者出生"):
		runners.append(Vector2(float(pt[0]) + 0.5, float(pt[1]) + 0.5))
	var hunters := points("裁決者出生")
	if hunters.size() != 1 or runners.size() != 4:
		return {}
	var hunter: Array = hunters[0]
	return {"id": "town_v02" if dense else "town_v01", "width": WIDTH, "height": HEIGHT, "rows": rows,
		"dense_occluders": dense_cells,
		"full_occluders": full_occluders, "camera_cover_heights": camera_cover_heights, "machines": machines, "gates": gates,
		"chairs": chairs_out, "pallets": pallets, "windows": windows,
		"survivor_spawns": runners, "hunter_spawn": Vector2(float(hunter[0]) + 0.5, float(hunter[1]) + 0.5)}

func _point_def(id: String, pt: Array) -> Dictionary:
	var tx := int(pt[0])
	var ty := int(pt[1])
	return {"id": id, "tx": tx, "ty": ty, "x": float(tx) + 0.5, "y": float(ty) + 0.5}

func _numbered_defs(cells: Array, prefix: String, label: String) -> Array[Dictionary]:
	var defs: Array[Dictionary] = []
	for pt: Array in cells:
		var index := defs.size() + 1
		var d := _point_def(prefix + str(index), pt)
		d["label"] = label + " " + str(index)
		defs.append(d)
	return defs

## 成功時回傳新增的整格遮擋；失敗回傳空字典，不留下部分配置。
func dense_occluder_cells() -> Dictionary:
	if _rows.is_empty():
		return {}
	var path := "res://assets/maps/town_v01/town_density_v02.json"
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary or data.get("version") != "town_density_v02" or data.get("base") != "town_v01":
		return {}
	var dimensions: Variant = data.get("dimensions")
	if not dimensions is Array or dimensions.size() != 2 or dimensions[0] != WIDTH or dimensions[1] != HEIGHT:
		return {}
	var cells: Variant = data.get("new_full_occluder_cells")
	if not cells is Array or cells.is_empty():
		return {}
	var result: Dictionary = {}
	var reserved := _overlay_cells.duplicate()
	for group: Array in _points.values():
		for pt: Array in group:
			reserved[Vector2i(int(pt[0]), int(pt[1]))] = true
	for turn: Dictionary in _turns:
		for pt: Array in turn["approaches"]:
			reserved[Vector2i(int(pt[0]), int(pt[1]))] = true
	for pt: Variant in cells:
		if not pt is Array or pt.size() != 2:
			return {}
		for value: Variant in pt:
			if typeof(value) not in [TYPE_FLOAT, TYPE_INT] or float(value) != floorf(float(value)):
				return {}
		var cell := Vector2i(int(pt[0]), int(pt[1]))
		if cell.x <= 0 or cell.y <= 0 or cell.x >= WIDTH - 1 or cell.y >= HEIGHT - 1 or blocks_movement(cell) or reserved.has(cell) or result.has(cell):
			return {}
		result[cell] = true
	return result
