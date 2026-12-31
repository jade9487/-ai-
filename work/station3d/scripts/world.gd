class_name World
extends Node3D
## 3D 氣象站場景 v0.2.2｜三級牆體＋不對稱視角呈現（無霧區）
## 所有位置與狀態都從 StationRules 讀取；World 只負責呈現。
## - 高牆 '#'（Tier 3）：暖磚褐高牆（3.6m，雙方封死視線與透視）
## - 低牆／半高牆 '='（Tier 2）：淺砂岩半高牆（1.95m，擋求生視線、監管高視角可透視輪廓）
## - 矮墩／柱體 'o'（Tier 1）：灰藍低墩（0.88m，雙向可看、純走位卡位）
## - 窗戶 'W'：天青色窗框
## - 木板 'P'：暖琥珀橙木板（直立 / 放倒 / 踩碎）
## - 機台 'M'：電光藍 → 金黃 → 翠綠
## - 拘束椅 'C'：鮮紅底座（掛人時亮紅警示柱）
## - 逃生門 'G'：紫紅（未通電）→ 青綠（通電/開啟）

const TILE := 3.6
const PALLET_UPRIGHT_SCALE := 0.56
const W := StationRules.W
const H := StationRules.H

var actors := {}
var machines := {}
var gates := {}
var chairs := {}
var pallets := {}
var windows := {}
var ghosts := {}
var actor_xrays := {}

var _fx_root: Node3D
var _skill_root: Node3D
var _fp_root: Node3D
var _fp_nodes: Array = []
var _fp_mats: Array = []
var _fp_rim_mats: Array = []
var _fx: Array = []
var _aim_fan: MeshInstance3D
var _aim_mat: StandardMaterial3D
var _seal_nw: MeshInstance3D
var _seal_se: MeshInstance3D
var _wide_target_id: String = ""
var _env_meshes := {}
var _t := 0.0
var _map_root: Node3D
var _render_map_id := ""
const TownGeometry := preload("res://scripts/town_geometry.gd")

func _find_mesh_recursive(n: Node) -> Mesh:
	if n is MeshInstance3D and n.mesh != null:
		return n.mesh
	for ch in n.get_children():
		var m := _find_mesh_recursive(ch)
		if m != null:
			return m
	return null

func _load_env_mesh(asset_name: String) -> Mesh:
	if _env_meshes.has(asset_name):
		return _env_meshes[asset_name]
	var path := "res://assets/env/%s.glb" % asset_name
	var ps := load(path) as PackedScene
	if ps == null:
		return null
	var inst := ps.instantiate()
	var m := _find_mesh_recursive(inst)
	inst.free()
	_env_meshes[asset_name] = m
	return m

func _ready() -> void:
	build()

func build() -> void:
	StationRules.ensure_map()
	_build_env()
	_configure_map({})
	_fx_root = Node3D.new()
	_fx_root.name = "FX"
	add_child(_fx_root)
	_skill_root = Node3D.new()
	_skill_root.name = "SkillObjects"
	add_child(_skill_root)
	_ensure_fp_pool()
	_build_aim_fan()
	_build_actors()

func _configure_map(map: Dictionary) -> bool:
	var id := str(map.get("id", "legacy"))
	if id == _render_map_id and is_instance_valid(_map_root):
		return true
	var replacement := Node3D.new()
	replacement.name = "MapGeometry"
	if not map.is_empty():
		var geometry := TownGeometry.new()
		geometry.name = "TownGeometry"
		replacement.add_child(geometry)
		var err := geometry.populate(TILE, map.get("dense_occluders", {}))
		if err != OK:
			replacement.free()
			push_error("無法建立 %s 的 3D 地圖：%s" % [id, error_string(err)])
			return false
	if is_instance_valid(_map_root):
		remove_child(_map_root)
		_map_root.queue_free()
	_map_root = replacement
	add_child(_map_root)
	_render_map_id = id
	_seal_nw = null
	_seal_se = null
	for devices: Dictionary in [machines, gates, chairs, pallets, windows]:
		devices.clear()
	if map.is_empty():
		_build_floors()
		_build_walls()
	_build_devices(map)
	return true

func tw(x: float, y: float, h: float = 0.0) -> Vector3:
	var elevation := StationRules.elevation_at(x, y) if _render_map_id == "legacy" or _render_map_id.is_empty() else 0.0
	return Vector3(float(x) * TILE, elevation + h, float(y) * TILE)

func _std(color: Color, rough: float = 0.72, metal: float = 0.12, emis: Color = Color.BLACK, energy: float = 0.0, alpha: float = 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(color.r, color.g, color.b, alpha)
	m.roughness = rough
	m.metallic = metal
	if energy > 0.0:
		m.emission_enabled = true
		m.emission = emis
		m.emission_energy_multiplier = energy
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m

func _make_stone_tex(col_a: Color, col_b: Color, freq: float = 0.08, seed_v: int = 11, cellular: bool = false) -> NoiseTexture2D:
	var n := FastNoiseLite.new()
	n.seed = seed_v
	n.frequency = freq
	n.noise_type = FastNoiseLite.TYPE_CELLULAR if cellular else FastNoiseLite.TYPE_SIMPLEX
	n.fractal_octaves = 3
	var grad := Gradient.new()
	grad.set_color(0, col_a)
	grad.set_color(1, col_b)
	var tex := NoiseTexture2D.new()
	tex.width = 128
	tex.height = 128
	tex.seamless = true
	tex.noise = n
	tex.color_ramp = grad
	return tex

func _make_cobble_tex(base_col: Color, seed_v: int = 11, brick_rows: int = 8, brick_cols: int = 4) -> ImageTexture:
	# 《永夜小鎮》程式化哥德石板街磚紋理：交錯石磚縫＋每塊石板獨立色差與風化斑駁（徹底告別糊掉的雜訊迷彩地板！）
	var sz := 128
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var row_h := sz / brick_rows
	var col_w := sz / brick_cols
	var mortar := base_col.darkened(0.58)
	for py in range(sz):
		var r := py / row_h
		var ly := py % row_h
		var x_off := (col_w / 2) if (r % 2 == 1) else 0
		for px in range(sz):
			var sx := (px + x_off) % sz
			var c := sx / col_w
			var lx := sx % col_w
			if ly <= 1 or lx <= 1:
				img.set_pixel(px, py, mortar)
			else:
				var h_val: int = (r * 73 + c * 137 + seed_v * 31) & 255
				var shade := (float(h_val) / 255.0 - 0.5) * 0.22
				var grain := (float(((px * 19 + py * 43 + seed_v * 7) & 63)) / 63.0 - 0.5) * 0.07
				var edge_hi := 0.05 if (ly == 2 or lx == 2) else 0.0
				var edge_lo := -0.06 if (ly >= row_h - 1 or lx >= col_w - 1) else 0.0
				var k := shade + grain + edge_hi + edge_lo
				var col := base_col.lightened(k) if k > 0.0 else base_col.darkened(-k)
				img.set_pixel(px, py, col)
	return ImageTexture.create_from_image(img)

func _cobble_mat(base_col: Color, rough: float = 0.84, metal: float = 0.08, seed_v: int = 11, emis: Color = Color.BLACK, energy: float = 0.0) -> StandardMaterial3D:
	# 水平地板停用 uv1_triplanar（省 3 倍片元採樣，大幅拉高 GPU 幀率！）
	var m := _std(Color.WHITE, rough, metal, emis, energy)
	m.albedo_texture = _make_cobble_tex(base_col, seed_v, 8, 4)
	m.uv1_scale = Vector3(2.8, 2.8, 2.8)
	return m

func _stone_mat(base_col: Color, rough: float = 0.80, metal: float = 0.15, seed_v: int = 11, cellular: bool = false, emis: Color = Color.BLACK, energy: float = 0.0) -> StandardMaterial3D:
	var m := _std(Color.WHITE, rough, metal, emis, energy)
	m.albedo_texture = _make_stone_tex(base_col.darkened(0.24), base_col.lightened(0.16), 0.09 if cellular else 0.06, seed_v, cellular)
	m.uv1_scale = Vector3(2.6, 2.6, 2.6)
	return m

func _fx_mat(color: Color, alpha: float = 1.0, additive: bool = true) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if additive else BaseMaterial3D.BLEND_MODE_MIX
	m.albedo_color = Color(color.r, color.g, color.b, alpha)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.disable_receive_shadows = true
	return m

func _xray_mat(color: Color, alpha: float = 0.72) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	m.albedo_color = Color(color.r, color.g, color.b, alpha)
	m.no_depth_test = true
	m.disable_fog = true
	m.render_priority = 12
	m.disable_receive_shadows = true
	return m

func _box(sx: float, sy: float, sz: float) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = Vector3(sx, sy, sz)
	return m

func _cyl(top_r: float, bot_r: float, h: float, seg: int = 16) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = top_r
	m.bottom_radius = bot_r
	m.height = h
	m.radial_segments = seg
	return m

func _mi(mesh: Mesh, mat: Material, pos: Vector3 = Vector3.ZERO, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	if rot != Vector3.ZERO:
		mi.rotation = rot
	return mi

func _mk_label(text: String, color: Color, font_size: int = 44, pixel_size: float = 0.0055, y: float = 2.6) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font = UiKit.font_bold
	l.font_size = font_size
	l.pixel_size = pixel_size
	l.modulate = color
	l.outline_modulate = Color(0.05, 0.06, 0.08, 0.92)
	l.outline_size = 14
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.shaded = false
	l.position = Vector3(0, y, 0)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l

func _make_dirt_straw_tex(base_col: Color, fleck_col: Color, seed_v: int = 33) -> ImageTexture:
	# 馬廄／荒土專用紋理：深暖泥土顆粒＋散落金黃稻草／苔蘚細絲（徹底拉開與石板路的地面質感差！）
	var sz := 128
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	for py in range(sz):
		for px in range(sz):
			var h1: int = (px * 37 + py * 91 + seed_v * 53) & 255
			var h2: int = ((px / 2) * 73 + (py / 2) * 149 + seed_v * 17) & 255
			var k: float = (float(h1) / 255.0 - 0.5) * 0.24 + (float(h2) / 255.0 - 0.5) * 0.14
			var col := base_col.lightened(k) if k > 0.0 else base_col.darkened(-k)
			# 偶爾出現細短斜向稻草／苔蘚絲
			var straw_h: int = ((px + py * 3) * 29 + (py / 3) * 101 + seed_v * 13) & 511
			if straw_h < 18:
				col = col.lerp(fleck_col, 0.55)
			img.set_pixel(px, py, col)
	return ImageTexture.create_from_image(img)

func _dirt_mat(base_col: Color, fleck_col: Color, rough: float = 0.94, seed_v: int = 33) -> StandardMaterial3D:
	var m := _std(Color.WHITE, rough, 0.03)
	m.albedo_texture = _make_dirt_straw_tex(base_col, fleck_col, seed_v)
	m.uv1_scale = Vector3(2.8, 2.8, 2.8)
	return m

func _make_timber_tex(base_col: Color, seam_col: Color, seed_v: int = 51) -> ImageTexture:
	# 風化深木板紋理（橫向木紋＋木板接縫＋細木節），讓矮牆與斜向木柵呈現哥德小鎮木構質感！
	var sz := 128
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	for py in range(sz):
		var is_seam: bool = (py % 22 == 0 or py % 22 == 1)
		for px in range(sz):
			var grain: float = sin(float(px) * 0.16 + float((py / 22) * 19 + seed_v)) * 0.08
			var noise: float = (float(((px * 29 + py * 83 + seed_v * 41) & 255)) / 255.0 - 0.5) * 0.16
			var k := grain + noise
			var col := base_col.lightened(k) if k > 0.0 else base_col.darkened(-k)
			if is_seam:
				col = col.lerp(seam_col, 0.72)
			img.set_pixel(px, py, col)
	return ImageTexture.create_from_image(img)

func _wood_mat(base_col: Color, seam_col: Color = Color("140d09"), rough: float = 0.88, seed_v: int = 51) -> StandardMaterial3D:
	var m := _std(Color.WHITE, rough, 0.06)
	m.albedo_texture = _make_timber_tex(base_col, seam_col, seed_v)
	m.uv1_scale = Vector3(2.0, 2.0, 2.0)
	return m

func _build_angled_timber_prop(pr: Dictionary, wood_m: Material, iron_m: Material) -> Node3D:
	# 空心透光木柵欄（1:1 對齊 rules.gd OBB (hx, hy)）：細橫梁＋三木柱＋細斜撐，橫梁之間完全鏤空可透視！
	var root := Node3D.new()
	var hx_m: float = float(pr["hx"]) * TILE
	var hy_m: float = float(pr["hy"]) * TILE
	var full_w: float = hx_m * 2.0
	var full_d: float = hy_m * 2.0
	var stone_foot := _std(Color("3b424c"), 0.88, 0.08)
	root.position = Vector3(float(pr["x"]) * TILE, 0.0, float(pr["y"]) * TILE)
	root.rotation = Vector3(0.0, float(pr["rot"]), 0.0)
	# 兩條纖細橫欄（y=0.72 / 1.56），中間與底部大幅鏤空透光！
	for py in [0.72, 1.56]:
		var rail := _mi(_box(full_w, 0.16, maxf(0.14, full_d * 0.30)), wood_m, Vector3(0.0, py, 0.0))
		rail.visibility_range_end = float(pr.get("vis_end", 82.0))
		root.add_child(rail)
	# 左右＋中央三根方木立柱＋石墩底座
	for px_f in [-0.47, 0.0, 0.47]:
		var px_v: float = full_w * float(px_f)
		var foot := _mi(_box(0.32, 0.22, maxf(0.28, full_d * 0.62)), stone_foot, Vector3(px_v, 0.11, 0.0))
		foot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		foot.visibility_range_end = float(pr.get("vis_end", 82.0))
		root.add_child(foot)
		var post := _mi(_box(0.20, 1.88, maxf(0.20, full_d * 0.44)), wood_m, Vector3(px_v, 0.94, 0.0))
		post.visibility_range_end = float(pr.get("vis_end", 82.0))
		root.add_child(post)
	# 雙側細鐵 X 斜撐（保留空心柵欄感）
	for side_x in [-0.235, 0.235]:
		var brace := _mi(_box(full_w * 0.44, 0.08, maxf(0.10, full_d * 0.22)), iron_m, Vector3(full_w * side_x, 1.14, 0.0), Vector3(0.0, 0.0, 0.42 if side_x < 0.0 else -0.42))
		brace.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		brace.visibility_range_end = float(pr.get("vis_end", 82.0))
		root.add_child(brace)
	return root

func _build_starry_sky() -> void:
	# 深邃星空穹頂（420 顆冷藍／暖金／淡紫星點＋淡淡星河光帶，0.05ms 極低負擔！）
	var star_root := Node3D.new()
	star_root.name = "StarrySky"
	star_root.position = Vector3(float(W) * TILE * 0.5, 0.0, float(H) * TILE * 0.5)
	add_child(star_root)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261230
	var star_cols := [Color("e0f2fe"), Color("fef08a"), Color("ddd6fe")]
	for ci in range(star_cols.size()):
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		var cnt := 140
		mm.instance_count = cnt
		var sm := SphereMesh.new()
		sm.radius = 0.55 if ci == 0 else 0.42
		sm.height = sm.radius * 2.0
		sm.radial_segments = 6
		sm.rings = 4
		mm.mesh = sm
		for i in range(cnt):
			var az: float = rng.randf() * TAU
			var el: float = rng.randf_range(0.14, 1.48)
			var dist: float = rng.randf_range(210.0, 265.0)
			var px: float = cos(az) * cos(el) * dist
			var py: float = sin(el) * dist
			var pz: float = sin(az) * cos(el) * dist
			var sc: float = rng.randf_range(0.55, 1.65)
			mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * sc), Vector3(px, py, pz)))
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		var smat := StandardMaterial3D.new()
		smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		smat.albedo_color = star_cols[ci]
		smat.emission_enabled = true
		smat.emission = star_cols[ci]
		smat.emission_energy_multiplier = 2.2
		smat.disable_fog = true
		mmi.material_override = smat
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		star_root.add_child(mmi)

func _build_env() -> void:
	# 《黑夜君臨》星空冷月哥德奇幻氛圍：深邃星空夜幕＋克制月光＋柔和遠景大氣霧
	var we := WorldEnvironment.new()
	var env := Environment.new()
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color("040712")
	sky_mat.sky_horizon_color = Color("131f36")
	sky_mat.ground_bottom_color = Color("060910")
	sky_mat.ground_horizon_color = Color("10192b")
	sky_mat.sun_curve = 0.06
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("5a759c")
	env.ambient_light_energy = 0.44
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	env.glow_bloom = 0.11
	env.glow_intensity = 0.38
	env.glow_hdr_threshold = 1.15
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_light_color = Color("121d30")
	env.fog_depth_begin = 16.0
	env.fog_depth_end = 76.0
	env.fog_depth_curve = 1.0
	env.fog_aerial_perspective = 0.45
	we.environment = env
	add_child(we)
	_build_starry_sky()

	# 主月光（陰影距離精準對齊視野 74m：遠處已進霧區不再浪費 GPU 畫陰影，近戰陰影更銳利、幀率暴升！）
	var moon := DirectionalLight3D.new()
	moon.light_color = Color("b8d4fa")
	moon.light_energy = 1.02
	moon.rotation_degrees = Vector3(-46.0, -34.0, 0.0)
	moon.shadow_enabled = true
	moon.shadow_bias = 0.04
	moon.directional_shadow_max_distance = 74.0
	add_child(moon)

	# 背側暗藍灰輪廓補光
	var rim := DirectionalLight3D.new()
	rim.light_color = Color("4f698c")
	rim.light_energy = 0.34
	rim.rotation_degrees = Vector3(-30.0, 148.0, 0.0)
	rim.shadow_enabled = false
	add_child(rim)

func _build_floors() -> void:
	# 《永夜小鎮》多地貌材質分區：馬廄暖泥草地／事務所深石板／中央廣場青磚／東街苔石／西街泥礫道，告別單一重複地板！
	var reg_mats := {
		"strong_nw": _dirt_mat(Color("34271e"), Color("8f7339"), 0.94, 21),                # NW 馬廄：深暖泥地＋散落稻草
		"strong_se": _cobble_mat(Color("222733"), 0.76, 0.16, 28),                         # SE 事務所：規整深石板地磚
		"mid_loop": _cobble_mat(Color("2a3342"), 0.82, 0.10, 35),                          # 中央廣場：風化青灰石板
		"east_loop": _dirt_mat(Color("222d2a"), Color("3c5a47"), 0.92, 42),                # 東街廢墟：潮濕苔土石坪
		"corner_w": _dirt_mat(Color("2d2926"), Color("4a423a"), 0.95, 49),                 # 西街車轍：暗褐泥礫路
		"corner_ne": _stone_mat(Color("25303b"), 0.84, 0.14, 56, true),                    # 東北發電坪：粗鑿荒石
		"weak_north": _cobble_mat(Color("2c3648"), 0.78, 0.14, 63),                        # 北門月光大道：冷月銀灰石道
		"weak_south": _dirt_mat(Color("2d2724"), Color("6c5838"), 0.93, 70),               # 南門與小木屋：暖土落葉道
		"basement_nw": _cobble_mat(Color("1c1428"), 0.72, 0.12, 77, Color("3b1259"), 0.16),
		"basement_se": _cobble_mat(Color("1c1428"), 0.72, 0.12, 84, Color("3b1259"), 0.16)
	}

	var reg_tiles := {}
	for k in StationRules.REGION_COLORS.keys():
		reg_tiles[k] = []

	for ty in range(H):
		for tx in range(W):
			var rk := StationRules.region_of(tx, ty)
			reg_tiles[rk].append(Vector2i(tx, ty))

	var tile_mesh := _box(TILE, 0.14, TILE)
	for k in reg_tiles.keys():
		var list: Array = reg_tiles[k]
		if list.is_empty():
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.instance_count = list.size()
		mm.mesh = tile_mesh
		for i in range(list.size()):
			var v: Vector2i = list[i]
			var elev: float = StationRules.elevation_at(float(v.x) + 0.5, float(v.y) + 0.5)
			var xf := Transform3D(Basis.IDENTITY, Vector3((float(v.x) + 0.5) * TILE, elev - 0.07, (float(v.y) + 0.5) * TILE))
			mm.set_instance_transform(i, xf)
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = reg_mats[k]
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_map_root.add_child(mmi)

	# 外圍荒野石坪（以四條外框地帶圍繞場地外緣，徹底避免穿過下沉至 -2.0m 的兩座深淵地下室！）
	var outer_ground_mat := _stone_mat(Color("111824"), 0.94, 0.04, 77, false)
	var aw_m: float = float(W) * TILE
	var ah_m: float = float(H) * TILE
	var pad: float = 110.0
	for strip in [
		[Vector3(aw_m + pad * 2.0, 0.2, pad), Vector3(aw_m * 0.5, -0.35, -pad * 0.5)],
		[Vector3(aw_m + pad * 2.0, 0.2, pad), Vector3(aw_m * 0.5, -0.35, ah_m + pad * 0.5)],
		[Vector3(pad, 0.2, ah_m), Vector3(-pad * 0.5, -0.35, ah_m * 0.5)],
		[Vector3(pad, 0.2, ah_m), Vector3(aw_m + pad * 0.5, -0.35, ah_m * 0.5)]
	]:
		var og := _mi(_box(strip[0].x, strip[0].y, strip[0].z), outer_ground_mat, strip[1])
		og.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_map_root.add_child(og)

	# 深淵地下室中央緋紅符文地毯＋幽暗紅紫氛圍燈（讓地下室立體分明不再漆黑！）
	var rug_mat := _std(Color("7f1d1d"), 0.7, 0.1, Color("dc2626"), 0.55)
	_map_root.add_child(_mi(_box(TILE * 4.2, 0.05, TILE * 1.15), rug_mat, Vector3(3.5 * TILE, -1.97, 3.0 * TILE)))
	_map_root.add_child(_mi(_box(TILE * 4.2, 0.05, TILE * 1.15), rug_mat, Vector3(52.5 * TILE, -1.97, 39.0 * TILE)))
	for b_lpos in [Vector3(3.5 * TILE, 0.4, 3.0 * TILE), Vector3(52.5 * TILE, 0.4, 39.0 * TILE)]:
		var bl := OmniLight3D.new()
		bl.light_color = Color("d97777")
		bl.light_energy = 2.2
		bl.omni_range = 18.0
		bl.distance_fade_enabled = true
		bl.distance_fade_begin = 28.0
		bl.distance_fade_length = 12.0
		bl.shadow_enabled = false
		bl.position = b_lpos
		_map_root.add_child(bl)

func _build_walls() -> void:
	# 《黑夜君臨》哥德遺跡三級薄牆＋角柱建築結構（0.50m 薄石牆＋0.68m 石柱＋石板紋理，徹底消除 1.8m 肥方塊遮擋與鏡頭擠壓！）
	var high_outer_mat := _stone_mat(Color("161d29"), 0.88, 0.18, 101, false)
	var high_nw_mat := _stone_mat(Color("262028"), 0.84, 0.14, 102, true)
	var high_se_mat := _stone_mat(Color("1d232e"), 0.80, 0.22, 103, true)
	var high_ruin_mat := _stone_mat(Color("222b38"), 0.84, 0.16, 104, true)
	var high_base_mat := _stone_mat(Color("141724"), 0.82, 0.20, 105, false, Color("2e1065"), 0.12)
	var high_cap_mat := _std(Color("2d384a"), 0.68, 0.26)
	var half_mat := _stone_mat(Color("73859c"), 0.74, 0.14, 106, true)
	var half_cap_mat := _std(Color("2e3b4e"), 0.52, 0.38)
	var bollard_mat := _stone_mat(Color("4b5f78"), 0.56, 0.32, 107, false)
	var bollard_rune := _std(Color("7dd3fc"), 0.30, 0.20, Color("38bdf8"), 0.95)

	var outer_pos: Array = []
	var nw_pos: Array = []
	var se_pos: Array = []
	var ruin_pos: Array = []
	var base_pos: Array = []
	var half_pos: Array = []
	var bollard_pos: Array = []
	for ty in range(H):
		var row: String = StationRules.MAP_ROWS[ty]
		for tx in range(W):
			var c := row[tx]
			if c == "#":
				if tx == 0 or ty == 0 or tx == W - 1 or ty == H - 1:
					outer_pos.append(Vector2i(tx, ty))
				elif (tx <= 8 and ty <= 5) or (tx >= 47 and ty >= 36):
					base_pos.append(Vector2i(tx, ty))
				else:
					var rz := StationRules.region_of(tx, ty)
					if rz == "strong_nw":
						nw_pos.append(Vector2i(tx, ty))
					elif rz == "strong_se":
						se_pos.append(Vector2i(tx, ty))
					else:
						ruin_pos.append(Vector2i(tx, ty))
			elif c == "=":
				half_pos.append(Vector2i(tx, ty))
			elif c == "o":
				bollard_pos.append(Vector2i(tx, ty))

	# 地圖外圍 6.8m 巨型堡壘圍牆；地下室圍牆改與外牆一致的石紋＋壓頂帽簷（告別突兀無紋理黑紫大方塊！）
	_add_wall_mm(outer_pos, TILE, 6.8, high_outer_mat)
	_add_wall_mm(outer_pos, TILE + 0.08, 0.24, high_cap_mat, 6.8)
	_add_wall_mm(base_pos, TILE - 0.02, 7.2, high_outer_mat, -2.0)
	_add_wall_mm(base_pos, TILE + 0.06, 0.22, high_cap_mat, 5.2)

	var timber_half_mat := _wood_mat(Color("4c3829"), Color("18100a"), 0.88, 61)
	var timber_high_mat := _stone_mat(Color("2b2628"), 0.86, 0.14, 108, true)
	var iron_dark_prop := _std(Color("1c2028"), 0.55, 0.65)
	var high_inner_all: Array = []
	high_inner_all.append_array(nw_pos)
	high_inner_all.append_array(se_pos)
	high_inner_all.append_array(ruin_pos)
	_add_blender_wall_mm(high_inner_all, "wall_pillar_high", "wall_span_high", 0.0, timber_high_mat)
	_add_blender_wall_mm(half_pos, "wall_pillar_half", "wall_span_half", 0.0, timber_half_mat)
	_add_blender_prop_mm(bollard_pos, "bollard_rune")

	# 三座標誌性地標大建築（NW 永夜馬廄／SE 永夜事務所／SW 小木屋，高挑 8.2m 屋頂絕不卡鏡頭！）
	var nw_lm := _load_env_mesh("landmark_nw_belfry")
	if nw_lm != null:
		_map_root.add_child(_mi(nw_lm, null, Vector3(11.0 * TILE, 0.0, 10.0 * TILE)))
	var se_lm := _load_env_mesh("landmark_se_foundry")
	if se_lm != null:
		_map_root.add_child(_mi(se_lm, null, Vector3(45.0 * TILE, 0.0, 32.0 * TILE)))
	var sw_lm := _load_env_mesh("landmark_sw_shack")
	if sw_lm != null:
		_map_root.add_child(_mi(sw_lm, null, Vector3(11.5 * TILE, 0.0, 36.2 * TILE)))

	# 3D 場景實體物件（巨石、樹脂枯樹、乾草堆、事務所長木桌、斜向木柵）直接由 StationRules.WORLD_PROPS 單一真相表生成，100% 同步碰撞箱！
	var prop_mesh_cache := {}
	for pr in StationRules.WORLD_PROPS:
		var kind: String = str(pr["kind"])
		if kind == "angled_timber_wall":
			_map_root.add_child(_build_angled_timber_prop(pr, timber_half_mat, iron_dark_prop))
			continue
		if not prop_mesh_cache.has(kind):
			prop_mesh_cache[kind] = _load_env_mesh(kind)
		var pm: Mesh = prop_mesh_cache[kind]
		if pm == null:
			continue
		var pmi := _mi(pm, null, Vector3(float(pr["x"]) * TILE, 0.0, float(pr["y"]) * TILE), Vector3(0.0, float(pr["rot"]), 0.0))
		var psc: float = float(pr.get("scale", 1.0))
		if absf(psc - 1.0) > 0.001:
			pmi.scale = Vector3.ONE * psc
		if not bool(pr.get("shadow", false)):
			pmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pmi.visibility_range_end = float(pr.get("vis_end", 80.0))
		_map_root.add_child(pmi)

	# 地面低矮荒草叢（草地專屬）＋石板／泥地自然銜接緣石＋解說友善小地標！
	_build_floor_transitions()
	_build_grass_tufts()
	_build_zone_landmarks()

	# 《永夜小鎮》高掛鍛鐵暖琥珀街燈（啟用距離淡出：42m 外自動關閉光源計算，零遠距 GPU 光照浪費！）
	var lamp_iron := _std(Color("141821"), 0.42, 0.82)
	var lamp_glow := _std(Color("ffbe55"), 0.20, 0.10, Color("ff9e2c"), 3.2)
	var lamp_spots := [
		Vector2(15.5, 6.5),   # 北西馬廄東口
		Vector2(21.5, 15.5),  # 中央廣場北口
		Vector2(34.5, 24.5),  # 中央廣場東南口
		Vector2(40.5, 28.5),  # 南東事務所西口
		Vector2(13.5, 33.5),  # 西南小木屋北口牆邊（避開 P18 11.5,33.5）
		Vector2(48.5, 14.5),  # 東街殘垣口
		Vector2(31.5, 4.5),   # 北月亮門護擋西端
		Vector2(19.5, 37.5)   # 南月亮門護擋西端
	]
	for lp in lamp_spots:
		var lpos := Vector3(lp.x * TILE, 0.0, lp.y * TILE)
		var lpole := _mi(_cyl(0.06, 0.09, 5.1, 6), lamp_iron, lpos + Vector3(0, 2.55, 0))
		lpole.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		lpole.visibility_range_end = 86.0
		_map_root.add_child(lpole)
		var lbox := _mi(_box(0.42, 0.56, 0.42), lamp_glow, lpos + Vector3(0, 5.25, 0))
		lbox.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		lbox.visibility_range_end = 96.0
		_map_root.add_child(lbox)
		var ol := OmniLight3D.new()
		ol.light_color = Color("ffaa4c")
		ol.light_energy = 2.6
		ol.omni_range = 16.0
		ol.omni_attenuation = 1.45
		ol.distance_fade_enabled = true
		ol.distance_fade_begin = 40.0
		ol.distance_fade_length = 16.0
		ol.shadow_enabled = false
		ol.position = lpos + Vector3(0, 5.10, 0)
		_map_root.add_child(ol)

	# 場外遠景哥德遺跡剪影＋軍工廠級巨大冷月與荒野山巒（強化開闊尺度感，零碰撞負擔！）
	var moon_orb := SphereMesh.new()
	moon_orb.radius = 22.0
	moon_orb.height = 44.0
	var moon_mat := StandardMaterial3D.new()
	moon_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	moon_mat.albedo_color = Color("dbeafe")
	moon_mat.emission_enabled = true
	moon_mat.emission = Color("bfdbfe")
	moon_mat.emission_energy_multiplier = 1.65
	moon_mat.disable_fog = true
	var moon_mi := _mi(moon_orb, moon_mat, Vector3(-86.0, 78.0, -118.0))
	moon_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_map_root.add_child(moon_mi)
	var halo_orb := SphereMesh.new()
	halo_orb.radius = 33.0
	halo_orb.height = 66.0
	var halo_mat := _fx_mat(Color("60a5fa"), 0.14, true)
	halo_mat.disable_fog = true
	var halo_mi := _mi(halo_orb, halo_mat, Vector3(-86.0, 78.0, -118.0))
	halo_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_map_root.add_child(halo_mi)

	var bg_mat := _stone_mat(Color("0e1420"), 0.92, 0.10, 118, false)
	var bg_iron := _std(Color("0b0f18"), 0.55, 0.72)
	var bg_towers := [
		[Vector3(-30.0, 22.0, 28.0), Vector3(14.0, 44.0, 14.0)],
		[Vector3(-34.0, 16.0, 96.0), Vector3(16.0, 32.0, 12.0)],
		[Vector3(200.0, 24.0, 32.0), Vector3(15.0, 48.0, 15.0)],
		[Vector3(196.0, 17.0, 104.0), Vector3(14.0, 34.0, 16.0)],
		[Vector3(78.0, 25.0, -34.0), Vector3(20.0, 50.0, 14.0)],
		[Vector3(24.0, 20.0, -38.0), Vector3(16.0, 40.0, 14.0)],
		[Vector3(136.0, 21.0, -32.0), Vector3(15.0, 42.0, 12.0)],
		[Vector3(90.0, 18.0, 162.0), Vector3(18.0, 36.0, 12.0)]
	]
	for bt in bg_towers:
		var bmi := _mi(_box(bt[1].x, bt[1].y, bt[1].z), bg_mat, bt[0])
		bmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_map_root.add_child(bmi)
	var dead_trees := [
		Vector3(-12.0, 0.0, 12.0), Vector3(-14.0, 0.0, 48.0), Vector3(-10.0, 0.0, 88.0),
		Vector3(146.0, 0.0, 16.0), Vector3(148.0, 0.0, 58.0), Vector3(144.0, 0.0, 92.0),
		Vector3(32.0, 0.0, -12.0), Vector3(96.0, 0.0, -14.0), Vector3(44.0, 0.0, 114.0), Vector3(102.0, 0.0, 112.0)
	]
	for tp in dead_trees:
		var trunk := _mi(_cyl(0.18, 0.42, 7.8, 6), bg_iron, tp + Vector3(0.0, 3.9, 0.0), Vector3(0.08, 0.0, -0.06))
		trunk.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_map_root.add_child(trunk)
		var br1 := _mi(_cyl(0.06, 0.14, 3.6, 5), bg_iron, tp + Vector3(1.1, 6.2, 0.3), Vector3(0.25, 0.0, -0.78))
		br1.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_map_root.add_child(br1)
		var br2 := _mi(_cyl(0.05, 0.12, 3.0, 5), bg_iron, tp + Vector3(-1.0, 5.6, -0.4), Vector3(-0.30, 0.0, 0.72))
		br2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_map_root.add_child(br2)

	# 兩座地下室梯口封閉磚門（每局僅啟用一座，未啟用側以實體石門封死）
	_seal_nw = _mi(_box(TILE - 0.04, 3.4, 0.56), high_nw_mat, Vector3(7.5 * TILE, 1.7, 6.5 * TILE))
	_seal_nw.visible = false
	_map_root.add_child(_seal_nw)
	_seal_se = _mi(_box(TILE - 0.04, 3.4, 0.56), high_se_mat, Vector3(48.5 * TILE, 1.7, 35.5 * TILE))
	_seal_se.visible = false
	_map_root.add_child(_seal_se)

func _build_grass_tufts() -> void:
	# 單批次 MultiMesh 260 叢暗夜荒草（無陰影、62m 距離剔除，提供極強奔跑光流參照！）
	var rng := RandomNumberGenerator.new()
	rng.seed = 4099
	var spots: Array = []
	for _i in range(420):
		if spots.size() >= 260:
			break
		var tx: int = rng.randi_range(2, W - 3)
		var ty: int = rng.randi_range(2, H - 3)
		if StationRules.tile_at(tx, ty) != ".":
			continue
		# 與 _build_floors() 的泥土地貌對齊；石路、石坪與地下室不長草。
		var surface_region: String = StationRules.region_of(tx, ty)
		if surface_region not in ["strong_nw", "east_loop", "corner_w", "weak_south"]:
			continue
		var wx: float = (float(tx) + rng.randf_range(0.15, 0.85)) * TILE
		var wz: float = (float(ty) + rng.randf_range(0.15, 0.85)) * TILE
		spots.append([Vector3(wx, 0.0, wz), rng.randf() * TAU, rng.randf_range(0.75, 1.35)])
	if spots.is_empty():
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in range(3):
		var a: float = float(k) * (TAU / 3.0)
		var dx: float = cos(a) * 0.32
		var dz: float = sin(a) * 0.32
		st.add_vertex(Vector3(-dx, 0.0, -dz))
		st.add_vertex(Vector3(dx, 0.0, dz))
		st.add_vertex(Vector3(dx * 0.35, 0.46, dz * 0.35))
	st.generate_normals()
	var grass_mesh := st.commit()
	var gmat := _std(Color("243b2c"), 0.92, 0.02)
	gmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.instance_count = spots.size()
	mm.mesh = grass_mesh
	for i in range(spots.size()):
		var sp: Array = spots[i]
		var xf := Transform3D(Basis(Vector3.UP, float(sp[1])).scaled(Vector3.ONE * float(sp[2])), sp[0])
		mm.set_instance_transform(i, xf)
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = gmat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = 62.0
	_map_root.add_child(mmi)

func _is_stone_region(rk: String) -> bool:
	return rk in ["strong_se", "mid_loop", "weak_north", "corner_ne"]

func _build_floor_transitions() -> void:
	# 自動偵測石板區與草地／泥土區交界，生成 0.05m 低平風化銜接緣石帶，消除生硬網格切邊！
	var curb_xfs: Array = []
	for ty in range(1, H - 1):
		for tx in range(1, W - 1):
			var rk: String = StationRules.region_of(tx, ty)
			if not _is_stone_region(rk):
				continue
			if StationRules.region_of(tx, ty).begins_with("basement"):
				continue
			var cx := (float(tx) + 0.5) * TILE
			var cz := (float(ty) + 0.5) * TILE
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var nrk: String = StationRules.region_of(tx + d.x, ty + d.y)
				if nrk.begins_with("basement") or _is_stone_region(nrk):
					continue
				var pos := Vector3(cx + float(d.x) * TILE * 0.48, 0.025, cz + float(d.y) * TILE * 0.48)
				var rot := PI * 0.5 if d.x != 0 else 0.0
				curb_xfs.append(Transform3D(Basis(Vector3.UP, rot), pos))
	if curb_xfs.is_empty():
		return
	var cmat := _stone_mat(Color("3b444f"), 0.88, 0.06, 144, false)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.instance_count = curb_xfs.size()
	mm.mesh = _box(TILE + 0.14, 0.05, 0.46)
	for i in range(curb_xfs.size()):
		mm.set_instance_transform(i, curb_xfs[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = cmat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = 78.0
	_map_root.add_child(mmi)

func _build_zone_landmarks() -> void:
	# 解說友善小地標（高懸牌坊／地坪羅盤／區域特色雜物，零碰撞卡腳風險，一眼辨識馬廄／辦公室／小木屋／廣場／發電坪！）
	var wood_m := _wood_mat(Color("5c412d"), Color("1b120b"), 0.88, 83)
	var stone_m := _stone_mat(Color("3f4854"), 0.78, 0.18, 91, false)
	var brass_m := _std(Color("c99a45"), 0.34, 0.72)
	var glow_amber := _std(Color("f59e0b"), 0.25, 0.1, Color("fbbf24"), 2.0)

	# 區域招牌清單（高掛於入口／地標上方 y=3.6~4.8m，觀眾與解說一眼分區）
	var signs := [
		["西北馬廄", Vector3(15.5 * TILE, 4.9, 10.5 * TILE), Color("fde68a")],
		["東南辦公室", Vector3(40.5 * TILE, 4.9, 31.5 * TILE), Color("93c5fd")],
		["西南小木屋", Vector3(11.5 * TILE, 4.4, 33.0 * TILE), Color("fed7aa")],
		["中央廣場", Vector3(28.0 * TILE, 3.8, 20.5 * TILE), Color("e2e8f0")],
		["東北發電坪", Vector3(45.5 * TILE, 4.2, 6.0 * TILE), Color("7dd3fc")],
		["東街殘垣", Vector3(45.0 * TILE, 4.2, 18.0 * TILE), Color("bbf7d0")],
		["北門", Vector3(33.5 * TILE, 4.5, 2.2 * TILE), Color("ddd6fe")],
		["南門", Vector3(21.5 * TILE, 4.5, 39.8 * TILE), Color("ddd6fe")]
	]
	for sg in signs:
		var lbl := _mk_label(str(sg[0]), sg[2], 46, 0.0062, 0.0)
		lbl.position = sg[1]
		lbl.visibility_range_end = 78.0
		_map_root.add_child(lbl)

	# 中央廣場：貼地石雕羅盤紋徽（純視覺地表地標，0.03m 平貼無碰撞）
	var plaza_pos := Vector3(28.0 * TILE, 0.02, 20.5 * TILE)
	var compass_ring := _mi(_torus_mesh(3.2, 3.55, 32), brass_m, plaza_pos)
	compass_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_map_root.add_child(compass_ring)
	var compass_in := _mi(_torus_mesh(1.3, 1.52, 24), stone_m, plaza_pos + Vector3(0, 0.01, 0))
	compass_in.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_map_root.add_child(compass_in)
	for ka in [0.0, PI * 0.5]:
		var arm := _mi(_box(6.4, 0.04, 0.28), stone_m, plaza_pos, Vector3(0, ka, 0))
		arm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_map_root.add_child(arm)

	# 西北馬廄（草地／泥土區專屬雜物：空心繫馬木欄＋飲水槽，貼牆外裝飾不占走道）
	var hitch_p := Vector3(15.6 * TILE, 0.0, 12.2 * TILE)
	_map_root.add_child(_mi(_box(0.14, 1.15, 0.14), wood_m, hitch_p + Vector3(0, 0.57, -0.7)))
	_map_root.add_child(_mi(_box(0.14, 1.15, 0.14), wood_m, hitch_p + Vector3(0, 0.57, 0.7)))
	_map_root.add_child(_mi(_box(0.14, 0.14, 1.75), wood_m, hitch_p + Vector3(0, 1.05, 0)))

	# 東南辦公室（石板區專屬雜物：門廊雙銅柱燈籠與石雕楣樑，高於玩家頭頂 3.6m 不擋路）
	var off_p := Vector3(40.1 * TILE, 3.6, 31.5 * TILE)
	var arch_top := _mi(_box(0.45, 0.36, 3.8), stone_m, off_p)
	arch_top.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_map_root.add_child(arch_top)
	var off_lamp := _mi(_box(0.32, 0.42, 0.32), glow_amber, off_p + Vector3(-0.35, -0.35, 0))
	off_lamp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_map_root.add_child(off_lamp)

func _is_wall_connector(tx: int, ty: int) -> bool:
	if not StationRules.in_bounds(tx, ty):
		return false
	var c := StationRules.tile_at(tx, ty)
	return c == "#" or c == "=" or c == "W" or c == "P"

func _add_blender_wall_mm(list: Array, pillar_asset: String, span_asset: String, base_y: float = 0.0, mat_override: Material = null) -> void:
	if list.is_empty():
		return
	var half_t := TILE * 0.5
	var pillars: Array = []
	var span_xfs: Array = []
	for v in list:
		var tx: int = v.x
		var ty: int = v.y
		var cx := (float(tx) + 0.5) * TILE
		var cz := (float(ty) + 0.5) * TILE
		var cn := _is_wall_connector(tx, ty - 1)
		var cs := _is_wall_connector(tx, ty + 1)
		var cw := _is_wall_connector(tx - 1, ty)
		var ce := _is_wall_connector(tx + 1, ty)
		var is_straight_x := cw and ce and not cn and not cs
		var is_straight_z := cn and cs and not cw and not ce
		if not is_straight_x and not is_straight_z:
			pillars.append(Transform3D(Basis.IDENTITY, Vector3(cx, base_y, cz)))
		if cw:
			span_xfs.append(Transform3D(Basis.IDENTITY, Vector3(cx - half_t * 0.5, base_y, cz)))
		if ce:
			span_xfs.append(Transform3D(Basis.IDENTITY, Vector3(cx + half_t * 0.5, base_y, cz)))
		if cn:
			span_xfs.append(Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(cx, base_y, cz - half_t * 0.5)))
		if cs:
			span_xfs.append(Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(cx, base_y, cz + half_t * 0.5)))
	_emit_mesh_mm(pillars, _load_env_mesh(pillar_asset), mat_override)
	_emit_mesh_mm(span_xfs, _load_env_mesh(span_asset), mat_override)

func _add_blender_prop_mm(list: Array, asset_name: String, base_y: float = 0.0) -> void:
	if list.is_empty():
		return
	var xfs: Array = []
	for v in list:
		xfs.append(Transform3D(Basis.IDENTITY, Vector3((float(v.x) + 0.5) * TILE, base_y, (float(v.y) + 0.5) * TILE)))
	_emit_mesh_mm(xfs, _load_env_mesh(asset_name))

func _emit_mesh_mm(transforms: Array, mesh: Mesh, mat_override: Material = null) -> void:
	if transforms.is_empty() or mesh == null:
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.instance_count = transforms.size()
	mm.mesh = mesh
	for i in range(transforms.size()):
		mm.set_instance_transform(i, transforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	if mat_override != null:
		mmi.material_override = mat_override
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(mmi)

func _add_wall_mm(list: Array, sx: float, h: float, mat: Material, base_y: float = 0.0) -> void:
	if list.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.instance_count = list.size()
	mm.mesh = _box(sx, h, sx)
	for i in range(list.size()):
		var v: Vector2i = list[i]
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3((float(v.x) + 0.5) * TILE, base_y + h * 0.5, (float(v.y) + 0.5) * TILE)))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(mmi)

func _build_devices(map: Dictionary) -> void:
	var stone_dark := _std(Color("222b38"), 0.78, 0.25)
	var stone_light := _std(Color("5d6e82"), 0.70, 0.18)
	var iron_dark := _std(Color("181d26"), 0.42, 0.82)
	var gold_trim := _std(Color("b48a3e"), 0.35, 0.75)

	# 1) 封印石（7 座）— Blender 階梯黑曜祭壇＋四爪鍛鐵籠＋動態懸浮靈晶＋哥德震鳴高尖塔！
	var seal_stone_mesh := _load_env_mesh("seal_stone")
	for md in (map["machines"] if not map.is_empty() else StationRules.MACHINE_DEFS):
		var root := Node3D.new()
		root.position = tw(md["x"], md["y"])
		_map_root.add_child(root)
		var base := _mi(seal_stone_mesh, null)
		root.add_child(base)
		# 核心懸浮靈晶（依解封狀態變色）
		var core_mat := _std(Color("38bdf8"), 0.22, 0.25, Color("38bdf8"), 2.1)
		core_mat.disable_fog = true
		var core := _mi(_box(0.50, 0.86, 0.50), core_mat, Vector3(0, 1.68, 0), Vector3(0.25, PI * 0.25, 0.25))
		root.add_child(core)
		# 哥德靈塔尖頂（僅在有人解印時劇烈搖晃！）
		var antenna := Node3D.new()
		antenna.position = Vector3(0, 2.25, 0)
		root.add_child(antenna)
		antenna.add_child(_mi(_cyl(0.06, 0.16, 1.95, 6), iron_dark, Vector3(0, 0.98, 0)))
		antenna.add_child(_mi(_torus_mesh(0.26, 0.34, 16), gold_trim, Vector3(0, 1.65, 0)))
		antenna.add_child(_mi(_box(0.38, 0.56, 0.38), core_mat, Vector3(0, 2.22, 0), Vector3(0.3, PI * 0.25, 0.3)))
		# 穿牆透視輪廓
		var xray_mat := _xray_mat(Color("38bdf8"), 0.65)
		var xray_body := _mi(_cyl(0.42, 0.56, 1.9, 6), xray_mat, Vector3(0, 1.25, 0))
		xray_body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(xray_body)
		var xray_tip := _mi(_box(0.46, 0.58, 0.46), xray_mat, Vector3(0, 2.22, 0), Vector3(0, PI * 0.25, 0))
		xray_tip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		antenna.add_child(xray_tip)
		var lab := _mk_label(str(md["id"]), Color("bae6fd"), 38, 0.0052, 4.95)
		lab.no_depth_test = true
		root.add_child(lab)
		machines[md["id"]] = {
			"root": root, "core": core, "core_mat": core_mat, "base": base,
			"antenna": antenna, "xray_mat": xray_mat, "xray_body": xray_body, "xray_tip": xray_tip, "label": lab
		}

	# 2) 傳送陣（2 座）— Blender 雙巨柱哥德尖拱傳送門＋動態地面符文陣環＋可步入能量門幕！
	var warp_arch_mesh := _load_env_mesh("warp_array")
	for gd in (map["gates"] if not map.is_empty() else StationRules.GATE_DEFS):
		var root := Node3D.new()
		root.position = tw(gd["x"], gd["y"])
		_map_root.add_child(root)
		var mat := _std(Color("9333ea"), 0.28, 0.30, Color("c026d3"), 1.65)
		root.add_child(_mi(warp_arch_mesh, null))
		# 中央傳送能量幕＋地面符文陣雙環（適配 6.9m 宏偉月亮傳送門）
		var frame := _mi(_box(2.52, 5.45, 0.20), mat, Vector3(0, 2.82, 0))
		root.add_child(frame)
		root.add_child(_mi(_torus_mesh(1.45, 1.65, 28), mat, Vector3(0, 0.16, 0)))
		root.add_child(_mi(_torus_mesh(0.85, 0.98, 20), gold_trim, Vector3(0, 0.18, 0)))
		var gx_mat := _xray_mat(Color("f59e0b"), 0.72)
		var gx_mesh := _mi(_box(1.8, 3.4, 0.85), gx_mat, Vector3(0, 1.7, 0))
		gx_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		gx_mesh.visible = false
		root.add_child(gx_mesh)
		var lab := _mk_label(str(gd["label"]) + "\n未激活", Color("e9d5ff"), 42, 0.0054, 4.4)
		root.add_child(lab)
		gates[gd["id"]] = {"root": root, "frame": frame, "mat": mat, "xray_mesh": gx_mesh, "xray_mat": gx_mat, "label": lab}

	# 3) 封印尖刺（10 地面＋8 地下室 VIP）— Blender 黑曜儀式底座＋三根倒鉤黑鐵尖刺＋拘束紅光柱！
	var seal_spike_mesh := _load_env_mesh("seal_spike")
	var all_chair_defs: Array = []
	if map.is_empty():
		all_chair_defs.append_array(StationRules.CHAIR_DEFS)
		all_chair_defs.append_array(StationRules.BASEMENT_CHAIR_DEFS)
	else:
		all_chair_defs.append_array(map["chairs"])
	for cd in all_chair_defs:
		var is_vip: bool = bool(cd.get("basement", false))
		var root := Node3D.new()
		root.position = tw(float(cd["x"]), float(cd["y"]))
		_map_root.add_child(root)
		var seat_col := Color("881337") if is_vip else Color("7f1d1d")
		var seat_emis := Color("f43f5e") if is_vip else Color("dc2626")
		var seat_mat := _std(seat_col, 0.42, 0.45, seat_emis, 1.25 if is_vip else 0.75)
		var sp_mi := _mi(seal_spike_mesh, null)
		if is_vip:
			sp_mi.scale = Vector3(1.08, 1.12, 1.08)
		sp_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		sp_mi.visibility_range_end = 82.0
		root.add_child(sp_mi)
		root.add_child(_mi(_torus_mesh(0.48, 0.58, 18), seat_mat, Vector3(0, 0.36, 0)))
		root.add_child(_mi(_torus_mesh(0.32, 0.40, 16), seat_mat, Vector3(0, 1.85 if is_vip else 1.62, 0)))
		var cx_mat := _xray_mat(Color("ef4444"), 0.58)
		var cx_mesh := _mi(_cyl(0.48, 0.58, 2.0, 6), cx_mat, Vector3(0, 1.0, 0))
		cx_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cx_mesh.visible = false
		root.add_child(cx_mesh)
		var beacon_mat := _fx_mat(Color("ff3333"), 0.0)
		var beacon := _mi(_cyl(0.20, 0.28, 13.0, 10), beacon_mat, Vector3(0, 6.5, 0))
		root.add_child(beacon)
		var clab := _mk_label("", Color("fca5a5"), 44, 0.0054, 3.6)
		clab.no_depth_test = true
		clab.visible = false
		root.add_child(clab)
		chairs[cd["id"]] = {
			"root": root, "seat_mat": seat_mat, "xray_mesh": cx_mesh, "xray_mat": cx_mat,
			"beacon_mat": beacon_mat, "beacon": beacon, "label": clab,
			"basement": is_vip, "vault": str(cd.get("vault", ""))
		}

	# 4) 封鎖板（18 塊：安全／博弈／危險）— Blender 包鐵四木梁路障（修正方向：直立緊靠側牆留出通道、放倒橫跨兩牆封死缺口！）
	var pallet_mesh := _load_env_mesh("pallet_barricade")
	for pd in (map["pallets"] if not map.is_empty() else StationRules.PALLET_DEFS):
		var root := Node3D.new()
		root.position = tw(pd["x"], pd["y"])
		if str(pd.get("orient", "ew")) == "ns":
			root.rotation.y = PI * 0.5
		_map_root.add_child(root)
		var tier: String = str(pd.get("tier", "mindgame"))
		var trim_c := Color("f59e0b") if tier == "safe" else (Color("ef4444") if tier == "unsafe" else Color("d97706"))
		var plank := Node3D.new()
		plank.position = Vector3(-1.60, 0.0, 0.0)
		plank.scale.y = PALLET_UPRIGHT_SCALE
		plank.rotation = Vector3(0.0, 0.0, -0.10)
		root.add_child(plank)
		var p_mi := _mi(pallet_mesh, null)
		p_mi.visibility_range_end = 82.0
		plank.add_child(p_mi)
		# 頂緣微光分級識別條（安全金／博弈琥珀／危險赤紅）
		plank.add_child(_mi(_box(0.28, 0.10, 1.72), _std(trim_c, 0.35, 0.40, trim_c, 1.05), Vector3(0.0, 3.30, 0.0)))
		pallets[pd["id"]] = {"root": root, "plank": plank, "vis_state": "upright", "slam_t": 0.0}

	# 5) 跨越口（11 座）— Blender 哥德尖拱石窗框＋低矮窗台＋月藍翻越緣！
	var window_mesh := _load_env_mesh("window_arch")
	for wd in (map["windows"] if not map.is_empty() else StationRules.WINDOW_DEFS):
		var root := Node3D.new()
		root.position = tw(wd["x"], wd["y"])
		if str(wd.get("orient", "ew")) == "ns":
			root.rotation.y = PI * 0.5
		_map_root.add_child(root)
		var w_mi := _mi(window_mesh, null)
		w_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		w_mi.visibility_range_end = 84.0
		root.add_child(w_mi)
		windows[wd["id"]] = root

func _build_aim_fan() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half := deg_to_rad(55.0)
	var r := 1.75 * TILE
	var segs := 18
	for i in range(segs):
		var a0 := -half + float(i) / float(segs) * (half * 2.0)
		var a1 := -half + float(i + 1) / float(segs) * (half * 2.0)
		st.add_vertex(Vector3.ZERO)
		st.add_vertex(Vector3(cos(a0) * r, 0.0, sin(a0) * r))
		st.add_vertex(Vector3(cos(a1) * r, 0.0, sin(a1) * r))
	var mat := _fx_mat(Color("ff5c7a"), 0.28)
	_aim_fan = _mi(st.commit(), mat, Vector3(0, 0.14, 0))
	_aim_fan.visible = false
	add_child(_aim_fan)

func _build_actors() -> void:
	var defs := [
		["R", "裁決者"],
		["S1", "破陣者 1"], ["S2", "破陣者 2"], ["S3", "破陣者 3"], ["S4", "破陣者 4"]
	]
	for d in defs:
		var av := ActorView.new()
		av.name = "Actor_" + d[0]
		add_child(av)
		av.setup(d[0], d[1])
		actors[d[0]] = av
		# 穿牆透視人形輪廓（用於低牆穿透、倒地／上椅隊友透視）
		var xmat := _xray_mat(Color("fb923c"), 0.72)
		var xroot := Node3D.new()
		xroot.visible = false
		add_child(xroot)
		var xm := _mi(_cyl(0.32, 0.36, 1.55, 10), xmat, Vector3(0, 0.9, 0))
		xm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		xroot.add_child(xm)
		actor_xrays[d[0]] = {"root": xroot, "mat": xmat, "mesh": xm}

func reset_round() -> void:
	clear_fx()
	_clear_skill_objects()
	_wide_target_id = ""
	_wide_aim_pos = Vector2(-1.0, -1.0)
	for av in actors.values():
		av.reset_motion()

func clear_fx() -> void:
	for f in _fx:
		if is_instance_valid(f["node"]):
			f["node"].queue_free()
	_fx.clear()

func sync(state: Dictionary, viewer: String, delta: float, cam_yaw: float, human_id: String, obs: Dictionary = {}) -> void:
	if not _configure_map(state.get("match_map", {})):
		return
	_t += delta
	var need_t: float = float(state["config"]["machine_decode_time"])
	var gate_t: float = float(state["config"]["gate_open_time"])

	# 地下室啟用側切換（未啟用側封閉磚門並隱藏該側 VIP 尖刺）
	var active_base: String = str(state.get("active_basement", "nw"))
	if _seal_nw != null:
		_seal_nw.visible = (active_base != "nw")
	if _seal_se != null:
		_seal_se.visible = (active_base != "se")
	for cid in chairs.keys():
		var cd_v: Dictionary = chairs[cid]
		if bool(cd_v.get("basement", false)):
			var vr: Node3D = cd_v["root"]
			vr.visible = (str(cd_v.get("vault", "")) == active_base)

	# 封印石更新（資訊差原則：僅在「正在被修（workers > 0）」時才抖動並顯示進度強度！沒人修完全靜止）
	var shake_amps := [0.0, 0.065, 0.145, 0.23, 0.34]
	var shake_freqs := [0.0, 10.0, 17.0, 25.0, 34.0]
	var shake_cols := [Color("38bdf8"), Color("60a5fa"), Color("facc15"), Color("fb923c"), Color("ff4d6d")]
	for m in state["machines"]:
		var d: Dictionary = machines.get(m["id"], {})
		if d.is_empty():
			continue
		var pct := clampf(float(m["progress"]) / maxf(need_t, 1.0), 0.0, 1.0)
		var band_d: Dictionary = StationRules.machine_progress_band(float(m["progress"]), need_t)
		var s_lvl: int = int(band_d["shake_level"])
		var is_working: bool = int(m["workers"]) > 0
		var mat: StandardMaterial3D = d["core_mat"]
		var core: MeshInstance3D = d["core"]
		var ant: Node3D = d["antenna"]
		var xmat: StandardMaterial3D = d["xray_mat"]
		var xbody: MeshInstance3D = d["xray_body"]
		var xtip: MeshInstance3D = d["xray_tip"]
		var lab: Label3D = d["label"]
		if bool(m["done"]):
			mat.albedo_color = Color("22c55e")
			mat.emission = Color("4ade80")
			mat.emission_energy_multiplier = 2.4
			core.position.x = 0.0
			ant.rotation = Vector3.ZERO
			xbody.visible = false
			xtip.visible = false
			lab.visible = (viewer != "regulator")
			lab.text = "%s\n已解封" % m["id"]
			lab.modulate = Color("86efac")
		else:
			# 僅在有人正在解印時才抖動並映色（增加裁決者資訊差！）
			var active_lvl: int = clampi(s_lvl, 1, 4) if is_working else 0
			var col: Color = shake_cols[active_lvl] if viewer == "regulator" else (shake_cols[active_lvl] if is_working else Color("38bdf8"))
			mat.albedo_color = col
			mat.emission = col
			mat.emission_energy_multiplier = (1.6 + float(active_lvl) * 0.5) if is_working else 1.15
			if is_working:
				var amp: float = float(shake_amps[active_lvl])
				var freq: float = float(shake_freqs[active_lvl])
				var sway: float = sin(_t * freq + float(m["tx"]) * 0.7) * amp
				core.position.x = sway * 0.45
				core.rotation.y = _t * (2.2 + float(active_lvl) * 1.8)
				ant.rotation.z = sway * 1.45
				ant.rotation.x = cos(_t * (freq * 0.85)) * amp * 0.5
			else:
				core.position.x = 0.0
				core.rotation.y = _t * 0.9
				ant.rotation = Vector3.ZERO
			# 穿牆透視：廣角選中目標一律變鮮紅高亮！平常監管透視靜止冷藍、修機時劇烈抖動變色
			var is_wide_sel: bool = viewer == "regulator" and _wide_target_id != "" and str(m["id"]) == _wide_target_id
			if is_wide_sel:
				var red_sel := Color("ff1e3c")
				mat.albedo_color = red_sel
				mat.emission = red_sel
				mat.emission_energy_multiplier = 3.8
				xbody.visible = true
				xtip.visible = true
				xmat.albedo_color = Color(1.0, 0.12, 0.22, 0.94)
				lab.visible = true
				lab.text = "▼ 選中 %s ▼" % m["id"]
				lab.modulate = Color("ff4d6d")
			elif viewer == "regulator":
				xbody.visible = true
				xtip.visible = true
				var pulse_a: float = (0.55 + float(active_lvl) * 0.08 + 0.16 * absf(sin(_t * 10.0))) if is_working else 0.36
				xmat.albedo_color = Color(col.r, col.g, col.b, clampf(pulse_a, 0.32, 0.90))
				lab.visible = true
				lab.text = "%s" % m["id"]
				lab.modulate = col.lightened(0.25)
			elif viewer == "survivor":
				xbody.visible = true
				xtip.visible = true
				xmat.albedo_color = Color(0.25, 0.75, 0.95, 0.24)
				lab.visible = true
				lab.text = "%s %d%%" % [m["id"], int(round(pct * 100.0))]
				lab.modulate = Color("bae6fd")
			else:
				xbody.visible = false
				xtip.visible = false
				lab.visible = true
				lab.text = "%s\n%d%%" % [m["id"], int(round(pct * 100.0))]
				lab.modulate = col.lightened(0.3)

	# 逃生門更新（通電後雙方穿牆透視大門位置）
	var powered := bool(state["gates_powered"])
	for g in state["gates"]:
		var d2: Dictionary = gates.get(g["id"], {})
		if d2.is_empty():
			continue
		var mat2: StandardMaterial3D = d2["mat"]
		var frame2: MeshInstance3D = d2["frame"]
		var gx_mesh: MeshInstance3D = d2["xray_mesh"]
		var gx_mat: StandardMaterial3D = d2["xray_mat"]
		var lab2: Label3D = d2["label"]
		if bool(g["open"]):
			mat2.albedo_color = Color(0.06, 0.85, 0.55, 0.28)
			mat2.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat2.emission = Color("34d399")
			mat2.emission_energy_multiplier = 3.2
			frame2.scale = Vector3(1.0, 1.0, 0.5 + 0.25 * sin(_t * 6.0))
			gx_mesh.visible = true
			gx_mat.albedo_color = Color(0.06, 0.85, 0.55, 0.70)
			lab2.no_depth_test = true
			lab2.text = "%s\n已開啟！走入陣眼" % g["label"]
			lab2.modulate = Color("a7f3d0")
		elif powered:
			var gpct := clampf(float(g["progress"]) / maxf(gate_t, 1.0), 0.0, 1.0)
			mat2.albedo_color = Color("f59e0b")
			mat2.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
			mat2.emission = Color("fbbf24")
			mat2.emission_energy_multiplier = 2.2
			frame2.scale = Vector3.ONE
			gx_mesh.visible = true
			gx_mat.albedo_color = Color(0.98, 0.68, 0.12, 0.65)
			lab2.no_depth_test = true
			lab2.text = ("%s\n已激活" % g["label"]) if viewer == "regulator" else ("%s\n開陣 %d%%" % [g["label"], int(round(gpct * 100.0))])
			lab2.modulate = Color("fde68a")
		else:
			mat2.albedo_color = Color("3b1d70")
			mat2.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
			mat2.emission = Color("6d28d9")
			mat2.emission_energy_multiplier = 0.85
			frame2.scale = Vector3.ONE
			gx_mesh.visible = false
			lab2.no_depth_test = false
			lab2.text = "%s\n未激活" % g["label"]
			lab2.modulate = Color("c4b5fd")

	# 封印尖刺更新：
	# 1) 有人被掛上時：雙方透視該尖刺＋紅光柱＋過半倒數
	# 2) 裁決者攝縛舉起破陣者時（carrying_id != null）：全圖透視所有可用空尖刺（含地下室 VIP 尖刺！）
	var cmax := float(state["config"]["chair_time"])
	var reg_cur: Dictionary = StationRules.regulator_of(state)
	var hunter_carrying: bool = (viewer == "regulator" and reg_cur.get("carrying_id", null) != null)
	for c in state["chairs"]:
		var d3: Dictionary = chairs.get(c["id"], {})
		if d3.is_empty():
			continue
		var is_vip_c: bool = bool(d3.get("basement", false))
		var root_c: Node3D = d3["root"]
		var bmat: StandardMaterial3D = d3["beacon_mat"]
		var cx_mesh: MeshInstance3D = d3["xray_mesh"]
		var cx_mat: StandardMaterial3D = d3["xray_mat"]
		var clab: Label3D = d3["label"]
		if bool(c.get("broken", false)):
			# 已被封逐淘汰的地面封印尖刺：直接隱藏消失，不再可被使用或透視！
			root_c.visible = false
			cx_mesh.visible = false
			clab.visible = false
			continue
		if c["occupant"] != null:
			var occ_p := StationRules.get_player(state, str(c["occupant"]))
			var half_p: bool = bool(occ_p.get("chair_half_passed", false))
			var left_s: int = maxi(0, int(ceil(cmax - float(occ_p.get("chair_time", 0.0)))))
			bmat.albedo_color = Color(1.0, 0.15, 0.18, 0.45 + 0.25 * sin(_t * (9.0 if half_p else 5.0)))
			cx_mesh.visible = true
			cx_mat.albedo_color = Color(1.0, 0.15, 0.20, 0.85)
			clab.visible = true
			clab.text = "%s 封逐 %ds\n%s" % [str(c["occupant"]), left_s, "【已過半封線！】" if half_p else "【未過半】"]
			clab.modulate = Color("ff4d6d") if half_p else Color("fde047")
		elif hunter_carrying and root_c.visible:
			bmat.albedo_color = Color(0.95, 0.20, 0.28, 0.18) if not is_vip_c else Color(0.85, 0.25, 0.95, 0.28)
			cx_mesh.visible = true
			cx_mat.albedo_color = Color(1.0, 0.30, 0.35, 0.72) if not is_vip_c else Color(0.90, 0.32, 1.0, 0.85)
			clab.visible = true
			clab.text = "VIP 尖刺" if is_vip_c else str(c["id"])
			clab.modulate = Color("f0abfc") if is_vip_c else Color("fca5a5")
		else:
			bmat.albedo_color = Color(1.0, 0.2, 0.2, 0.0)
			clab.visible = false
			cx_mesh.visible = false

	# 封鎖板動態動畫：放倒加速重砸＋揚塵衝擊波；擊碎木屑飛散！
	for pal in state["pallets"]:
		var d4: Dictionary = pallets.get(pal["id"], {})
		if d4.is_empty():
			continue
		var plank: Node3D = d4["plank"]
		var st_p: String = str(pal["state"])
		var prev_st: String = str(d4.get("vis_state", "upright"))
		if st_p != prev_st:
			d4["vis_state"] = st_p
			var ppos_w := tw(float(pal["x"]), float(pal["y"]), 0.0)
			if prev_st == "upright" and st_p == "dropped":
				d4["slam_t"] = 0.18
				spawn_pallet_slam(ppos_w)
			elif st_p == "broken":
				spawn_pallet_shatter(ppos_w)
		if st_p == "upright":
			plank.visible = true
			plank.position = Vector3(-1.60, 0.0, 0.0)
			plank.scale.y = PALLET_UPRIGHT_SCALE
			plank.rotation = Vector3(0.0, 0.0, -0.10)
		elif st_p == "dropped":
			plank.visible = true
			var sl_t: float = float(d4.get("slam_t", 0.0))
			if sl_t > 0.0:
				sl_t = maxf(0.0, sl_t - delta)
				d4["slam_t"] = sl_t
				var k_sl: float = 1.0 - sl_t / 0.18
				var ease_sl: float = k_sl * k_sl
				var bounce_sl: float = sin(k_sl * PI) * 0.08 if k_sl > 0.72 else 0.0
				plank.position = Vector3(-1.68, 0.14, 0.0)
				plank.scale.y = lerpf(PALLET_UPRIGHT_SCALE, 1.0, ease_sl)
				plank.rotation = Vector3(0.0, 0.0, lerpf(-0.10, -1.48, ease_sl) + bounce_sl)
			else:
				plank.position = Vector3(-1.68, 0.14, 0.0)
				plank.scale.y = 1.0
				plank.rotation = Vector3(0.0, 0.0, -1.48)
		else:
			plank.visible = false

	# 角色同步（依觀測者嚴格過濾 3D 可見性：高牆後隱藏、低牆穿透區標記輪廓動態）
	var reg: Dictionary = StationRules.regulator_of(state)
	var reg_vis_ids := {}
	var reg_sil_map := {}
	if viewer == "regulator" and not obs.is_empty():
		for v in obs.get("visible", []):
			reg_vis_ids[str(v["id"])] = true
		for sv in obs.get("silhouettes", []):
			reg_sil_map[str(sv["id"])] = str(sv.get("activity", "moving"))

	for p in state["players"]:
		var id := str(p["id"])
		var av: ActorView = actors.get(id, null)
		if av == null:
			continue
		av.set_char_role(str(p.get("char_id", "")))
		var st_p: String = str(p["state"])
		var gone := st_p == "escaped" or st_p == "eliminated"
		var visible_in_view := not gone
		var is_sil := false
		if visible_in_view:
			if viewer == "regulator" and id != "R":
				if reg_vis_ids.has(id):
					visible_in_view = true
				elif reg_sil_map.has(id):
					visible_in_view = true
					is_sil = true
				else:
					visible_in_view = false
			elif viewer == "survivor" and id == "R":
				visible_in_view = bool(obs.get("regulator", {}).get("visible", false))
		av.visible = visible_in_view
		var xr: Dictionary = actor_xrays.get(id, {})
		if not xr.is_empty():
			var xroot: Node3D = xr["root"]
			var xmat_a: StandardMaterial3D = xr["mat"]
			var show_xr := false
			if not gone and not obs.is_empty():
				if viewer == "regulator" and id != "R":
					if is_sil:
						show_xr = true
						xmat_a.albedo_color = Color(0.22, 0.78, 0.98, 0.70) # 低牆穿透青藍輪廓
					elif st_p == "downed" or st_p == "chaired":
						show_xr = true
						xmat_a.albedo_color = Color(1.0, 0.22, 0.28, 0.78) # 倒地／上椅紅輪廓
				elif viewer == "survivor" and id != "R" and id != human_id:
					if st_p == "downed" or st_p == "chaired" or st_p == "carried":
						show_xr = true
						xmat_a.albedo_color = Color(1.0, 0.42, 0.16, 0.85) # 倒地／上椅隊友橘紅穿牆輪廓
			xroot.visible = show_xr
			if show_xr:
				xroot.position = tw(float(p["x"]), float(p["y"]))
		if not visible_in_view:
			continue
		var extra_y: float = 0.0
		var disp_x: float = float(p["x"])
		var disp_y: float = float(p["y"])
		var ch := ""
		var vault_frac: float = -1.0
		var break_frac: float = -1.0
		if p["action"] != null:
			ch = str(p["action"]["type"])
			if ch == "break_pallet":
				break_frac = clampf(float(p["action"]["progress"]) / maxf(float(p["action"]["duration"]), 0.01), 0.0, 1.0)
			# 三段式自然跨窗／翻板曲線（起跳緩衝 → 快速過窗台 → 輕盈落地！）
			elif (ch == "vault_window" or ch == "vault_pallet") and p["action"].has("start") and p["action"].has("dest"):
				var v_raw: Vector2 = p["action"].get("raw_start", p["action"]["start"])
				var v_entry: Vector2 = p["action"]["start"]
				var v_dp: Vector2 = p["action"]["dest"]
				vault_frac = clampf(float(p["action"]["progress"]) / maxf(float(p["action"]["duration"]), 0.01), 0.0, 1.0)
				# 0~14% 先俐落對齊到洞口正前方（避免側邊斜穿牆框！）→ 14~90% 正向筆直跨過窗台 → 90~100% 落地緩衝
				if vault_frac < 0.14:
					var al_t: float = smoothstep(0.0, 0.14, vault_frac)
					disp_x = lerpf(v_raw.x, v_entry.x, al_t)
					disp_y = lerpf(v_raw.y, v_entry.y, al_t)
					extra_y = smoothstep(0.04, 0.14, vault_frac) * 0.24
				else:
					var move_t: float = smoothstep(0.14, 0.90, vault_frac)
					disp_x = lerpf(v_entry.x, v_dp.x, move_t)
					disp_y = lerpf(v_entry.y, v_dp.y, move_t)
					if vault_frac < 0.84:
						var mid_v: float = (vault_frac - 0.14) / 0.70
						extra_y = 0.24 + sin(mid_v * PI) * 0.72
					else:
						extra_y = lerpf(0.24, 0.0, smoothstep(0.84, 1.0, vault_frac))
		if bool(p.get("on_bastion", false)):
			extra_y = 2.05
		elif bool(p.get("burrowed", false)):
			extra_y = -0.85
		elif st_p == "chaired":
			# 拘束於封印尖刺上：拉高至尖刺底座上方直立受縛，絕不會埋進底座裡消失！
			extra_y = 0.58
		av.position = tw(disp_x, disp_y, extra_y)
		if not is_sil:
			av.set_facing(float(p["facing"]))
		var suf := ""
		if is_sil:
			suf = " [輪廓:%s]" % str(reg_sil_map.get(id, ""))
		elif bool(p.get("burrowed", false)):
			suf = " [埋地 %.0fs]" % float(p.get("burrow_t", 0.0))
		elif bool(p.get("on_bastion", false)):
			suf = " [土堡上]"
		elif float(p.get("gale_dash_t", 0.0)) > 0.0:
			suf = " [旋風突進]"
		elif float(p.get("gale_land_t", 0.0)) > 0.0:
			suf = " [落地收勢]"
		elif float(p.get("sage_self_t", 0.0)) > 0.0:
			suf = " [自修律動 %.0fs]" % float(p.get("sage_self_t", 0.0))
		elif float(p.get("shield_t", 0.0)) > 0.0:
			suf = " [舉盾]"
		elif st_p == "injured":
			suf = " [%.1f/2]" % float(p.get("hp", 1.0))
		elif st_p == "downed":
			suf = " [倒地]"
		elif st_p == "chaired":
			suf = " [拘 %ds]" % maxi(0, int(ceil(float(state["config"]["chair_time"]) - float(p["chair_time"]))))
		elif id == "R" and float(reg["stun_t"]) > 0.0:
			suf = " [震退]"
		elif id == "R" and float(reg["recovery"]) > 0.0:
			suf = " [收勢]"
		av.set_label(suf)
		var is_stun_a: bool = (id == "R" and float(reg["stun_t"]) > 0.0)
		var is_gale_a: bool = float(p.get("gale_dash_t", 0.0)) > 0.0
		var is_ch_a: bool = (st_p == "chaired")
		var wave_charge := 0.0
		if ch == "cast_wave":
			var wave_action: Dictionary = p["action"]
			wave_charge = clampf(float(wave_action.get("progress", 0.0)) / maxf(float(wave_action.get("duration", 0.20)), 0.001), 0.0, 1.0)
		av.update_actor(
			{"x": disp_x, "y": disp_y, "state": "downed" if st_p == "downed" else st_p},
			{"self": id == human_id, "channel": ch, "vault_frac": vault_frac, "break_frac": break_frac, "wave_charge": wave_charge, "stunned": is_stun_a, "gale_dash": is_gale_a, "chaired": is_ch_a},
			delta
		)
		# 被拘束在封印尖刺上的破陣者：周身顯示明顯緋紅鎖鏈光環，全場一眼看清人就在尖刺上！
		if is_ch_a:
			_skill_root.add_child(_mi(_torus_mesh(0.46, 0.56, 20), _mix_fx_mat(Color("ff3b5c"), 0.92), tw(disp_x, disp_y, extra_y + 0.85), Vector3(0.2, _t * 2.5, 0.15)))
		# 動態奔跑／突進揚塵粒子（每 ~0.26s 腳底輕揚塵，讓移動更有速度與重量感！）
		var spd2: float = float(p.get("vx", 0.0)) * float(p.get("vx", 0.0)) + float(p.get("vy", 0.0)) * float(p.get("vy", 0.0))
		if spd2 > 2.2 and st_p in ["healthy", "injured", "active"] and not bool(p.get("on_bastion", false)):
			if int(floor(_t * (14.0 if is_gale_a else 4.2))) != int(floor((_t - delta) * (14.0 if is_gale_a else 4.2))):
				spawn_dust(tw(disp_x, disp_y, 0.12), Color("67e8f9") if is_gale_a else Color("94a3b8"), 0.28 if is_gale_a else 0.18, 0.38)
		# 裁決者震暈頭頂旋轉金星光環
		if is_stun_a:
			var s_orb := Node3D.new()
			s_orb.position = tw(disp_x, disp_y, 2.75)
			_skill_root.add_child(s_orb)
			for sk in range(3):
				var sa: float = _t * 7.0 + float(sk) * (TAU / 3.0)
				s_orb.add_child(_mi(_box(0.16, 0.16, 0.16), _mix_fx_mat(Color("facc15"), 0.96), Vector3(cos(sa) * 0.55, sin(_t * 10.0 + float(sk)) * 0.06, sin(sa) * 0.55), Vector3(0.5, sa, 0.5)))

	_sync_footprints(state, viewer)
	_sync_skill_objects(state, viewer)

	# 裁決者紅光攻擊扇形（對標《第五人格》紅光提示！全視角依 reg["facing"] 精準顯示，回放與求生者皆看得見紅光！）
	var show_red_stain: bool = float(reg["recovery"]) <= 0.0 and reg["carrying_id"] == null
	if show_red_stain and viewer == "survivor" and not obs.is_empty():
		var r_info: Dictionary = obs.get("regulator", {})
		show_red_stain = (str(r_info.get("tier", "none")) == "clear")
	if show_red_stain:
		_aim_fan.visible = true
		_aim_fan.position = tw(float(reg["x"]), float(reg["y"]), 0.14)
		_aim_fan.rotation.y = -(float(reg["facing"])) if viewer != "regulator" else -(-cam_yaw - PI * 0.5)
	else:
		_aim_fan.visible = false

func set_wide_aim_target(tid: String) -> void:
	_wide_target_id = tid

var _wide_aim_pos := Vector2(-1.0, -1.0)
func set_wide_aim_pos(pos: Vector2) -> void:
	_wide_aim_pos = pos

func _ensure_fp_pool() -> void:
	if _fp_root != null:
		return
	_fp_root = Node3D.new()
	_fp_root.name = "Footprints"
	add_child(_fp_root)
	var rim_mesh := BoxMesh.new()
	rim_mesh.size = Vector3(0.34, 0.02, 0.60)
	var sole_mesh := BoxMesh.new()
	sole_mesh.size = Vector3(0.23, 0.028, 0.34)
	var toe_mesh := BoxMesh.new()
	toe_mesh.size = Vector3(0.21, 0.028, 0.15)
	var heel_mesh := BoxMesh.new()
	heel_mesh.size = Vector3(0.17, 0.028, 0.12)
	var pool_n: int = maxi(8, int(StationRules.CONFIG.get("footprint_max", 96)))
	for i in range(pool_n):
		var node := Node3D.new()
		node.name = "FP%d" % i
		node.visible = false
		var rim := MeshInstance3D.new()
		rim.mesh = rim_mesh
		var rmat := _mix_fx_mat(Color(0.02, 0.05, 0.10), 0.55)
		rim.material_override = rmat
		rim.position = Vector3(0.0, -0.012, 0.01)
		rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.add_child(rim)
		var gmat := _mix_fx_mat(Color("3fe8ff"), 0.9)
		var sole := MeshInstance3D.new()
		sole.mesh = sole_mesh
		sole.material_override = gmat
		sole.position = Vector3(0.0, 0.0, 0.01)
		sole.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.add_child(sole)
		var toe := MeshInstance3D.new()
		toe.mesh = toe_mesh
		toe.material_override = gmat
		toe.position = Vector3(0.0, 0.0, 0.225)
		toe.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.add_child(toe)
		var heel := MeshInstance3D.new()
		heel.mesh = heel_mesh
		heel.material_override = gmat
		heel.position = Vector3(0.0, 0.0, -0.205)
		heel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.add_child(heel)
		_fp_root.add_child(node)
		_fp_nodes.append(node)
		_fp_mats.append(gmat)
		_fp_rim_mats.append(rmat)

func _sync_footprints(state: Dictionary, viewer: String) -> void:
	# 足跡僅對裁決者與觀戰視角可見（破陣者視角永不顯示，且 3D 呈現一律單一中立色、不依角色分色）
	if _fp_root == null:
		return
	var fps: Array = []
	if viewer != "survivor":
		fps = state.get("footprints", [])
	var cfg: Dictionary = state["config"]
	var life: float = maxf(float(cfg.get("footprint_lifetime", 5.0)), 0.01)
	var now_t: float = float(state.get("time", 0.0))
	var n_fp: int = fps.size()
	for i in range(_fp_nodes.size()):
		var node: Node3D = _fp_nodes[i]
		if i >= n_fp:
			node.visible = false
			continue
		var f: Dictionary = fps[i]
		var age: float = now_t - float(f.get("t", now_t))
		if age < 0.0:
			age = 0.0
		if age >= life:
			node.visible = false
			continue
		var fresh: float = clampf(1.0 - age / life, 0.0, 1.0)
		var dx: float = float(f.get("dx", 1.0))
		var dy: float = float(f.get("dy", 0.0))
		var px: float = float(f["x"])
		var py: float = float(f["y"])
		# 左右腳交錯（垂直行進方向偏移 ±0.115）
		var side: float = 0.115 if (int(f.get("seq", 0)) % 2 == 0) else -0.115
		px += dy * side
		py += -dx * side
		node.visible = true
		node.position = tw(px, py, 0.04)
		node.rotation = Vector3(0.0, atan2(dx, dy), 0.0)
		var pulse: float = 1.0 + (0.10 * sin(_t * 8.0) if fresh > 0.86 else 0.0)
		var sc: float = (0.80 + 0.28 * fresh) * pulse
		node.scale = Vector3(sc, 1.0, sc)
		var col: Color = Color("ffb020") if bool(f.get("mixed", false)) else Color("3fe8ff")
		var alpha: float = clampf(0.34 + 0.66 * fresh, 0.0, 1.0)
		var gmat: StandardMaterial3D = _fp_mats[i]
		gmat.albedo_color = Color(col.r, col.g, col.b, alpha)
		var rmat: StandardMaterial3D = _fp_rim_mats[i]
		rmat.albedo_color = Color(0.02, 0.05, 0.10, 0.55 * alpha)

func _mix_fx_mat(color: Color, alpha: float = 0.80) -> StandardMaterial3D:
	# 非疊加混色高飽和材質：在明亮日間地板上絕不發白，保有鮮明實色與對比！
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	m.albedo_color = Color(color.r, color.g, color.b, alpha)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.disable_receive_shadows = true
	return m

func _torus_mesh(inner_r: float, outer_r: float, segs: int = 28) -> TorusMesh:
	var tm := TorusMesh.new()
	tm.inner_radius = maxf(0.05, inner_r)
	tm.outer_radius = maxf(inner_r + 0.04, outer_r)
	tm.rings = segs
	tm.ring_segments = 8
	return tm

func _clear_skill_objects() -> void:
	if _skill_root == null:
		return
	for child: Node in _skill_root.get_children():
		_skill_root.remove_child(child)
		child.queue_free()

func _sync_skill_objects(state: Dictionary, viewer: String) -> void:
	if _skill_root == null:
		return
	_clear_skill_objects()

	# 0) 廣角自由選點烈波：全圖可移動紅圈準星＋附近封印石高亮提示
	if viewer == "regulator" and (_wide_aim_pos.x >= 0.0 or _wide_target_id != ""):
		var reg_w := StationRules.regulator_of(state)
		var allow_gates_w: bool = int(reg_w.get("presence_tier", 0)) >= 2 and bool(state.get("gates_powered", false))
		var wide_list: Array = []
		for m in state.get("machines", []):
			if not bool(m["done"]):
				wide_list.append({"id": str(m["id"]), "x": float(m["x"]), "y": float(m["y"]), "active": int(m.get("workers", 0)) > 0, "kind": "machine"})
		if allow_gates_w:
			for g in state.get("gates", []):
				if not bool(g["open"]):
					wide_list.append({"id": str(g["id"]), "x": float(g["x"]), "y": float(g["y"]), "active": float(g.get("ping", 0.0)) > 0.0, "kind": "gate"})
		if _wide_aim_pos.x >= 0.0:
			var cur_root := Node3D.new()
			cur_root.position = tw(_wide_aim_pos.x, _wide_aim_pos.y, 0.0)
			_skill_root.add_child(cur_root)
			var zw_rad: float = 2.05 * TILE
			var pulse_r: float = zw_rad + 0.28 * sin(_t * 10.0)
			cur_root.add_child(_mi(_cyl(zw_rad, zw_rad, 0.12, 28), _mix_fx_mat(Color("dc2626"), 0.36), Vector3(0, 0.16, 0)))
			cur_root.add_child(_mi(_torus_mesh(pulse_r - 0.30, pulse_r + 0.18, 32), _mix_fx_mat(Color("ff1e3c"), 0.98), Vector3(0, 0.28, 0)))
			cur_root.add_child(_mi(_box(zw_rad * 2.0, 0.16, 0.32), _mix_fx_mat(Color("ff1e3c"), 0.92), Vector3(0, 0.32, 0), Vector3(0, _t * 1.6, 0)))
			cur_root.add_child(_mi(_box(0.32, 0.16, zw_rad * 2.0), _mix_fx_mat(Color("ff1e3c"), 0.92), Vector3(0, 0.32, 0), Vector3(0, _t * 1.6, 0)))
			cur_root.add_child(_mi(_cyl(0.45, 0.85, 22.0, 12), _mix_fx_mat(Color("ef4444"), 0.50), Vector3(0, 11.0, 0)))
			var wlbl := _mk_label("▼ 烈波落點%s ▼\n[左鍵施放]" % (" (" + _wide_target_id + ")" if _wide_target_id != "" else ""), Color("ff4d6d"), 58, 0.0108, 10.6)
			wlbl.no_depth_test = true
			cur_root.add_child(wlbl)
		for wt in wide_list:
			var wid: String = str(wt["id"])
			var is_sel: bool = (wid == _wide_target_id)
			var is_act: bool = bool(wt["active"])
			var wroot := Node3D.new()
			wroot.position = tw(float(wt["x"]), float(wt["y"]), 0.0)
			_skill_root.add_child(wroot)
			var idle_col := Color("ff1e3c") if is_sel else (Color("f97316") if is_act else Color("38bdf8"))
			var r_o: float = (2.1 + (0.25 * sin(_t * 10.0) if (is_act or is_sel) else 0.0)) * TILE
			wroot.add_child(_mi(_torus_mesh(r_o - 0.22, r_o + 0.10, 24), _mix_fx_mat(idle_col, 0.92 if is_sel else 0.82), Vector3(0, 0.22, 0)))
			wroot.add_child(_mi(_cyl(0.24, 0.36, 12.0, 10), _mix_fx_mat(idle_col, 0.34), Vector3(0, 6.0, 0)))
			var olbl := _mk_label("%s%s" % [wid, " ⚡" if is_act else ""], idle_col, 50, 0.0095, 7.6)
			olbl.no_depth_test = true
			wroot.add_child(olbl)

	# 0.5) 裁決者技能前搖蓄力特效（波動蓄氣球／烈波引導環）＋ 破陣者舉盾＆埋地土堆
	var reg := StationRules.regulator_of(state)
	if reg.get("action", null) != null:
		var ract: Dictionary = reg["action"]
		var rat: String = str(ract.get("type", ""))
		if rat == "cast_wave" or rat == "cast_zone_wave":
			var prog_c: float = clampf(float(ract["progress"]) / maxf(float(ract["duration"]), 0.01), 0.0, 1.0)
			var lv5_c: bool = int(ract.get("level", 3)) >= 5
			var ang_c: float = float(ract.get("aim", reg["facing"]))
			var col_c := Color("be123c") if lv5_c else (Color("7c3aed") if rat == "cast_zone_wave" else Color("0284c7"))
			var rim_c := Color("f59e0b") if lv5_c else Color("38bdf8")
			var cpos := tw(float(reg["x"]) + cos(ang_c) * 0.75, float(reg["y"]) + sin(ang_c) * 0.75, 1.15)
			var r_orb := lerpf(0.18, 0.52 if lv5_c else 0.36, prog_c)
			_skill_root.add_child(_mi(_cyl(r_orb, r_orb, r_orb * 1.4, 14), _mix_fx_mat(col_c, 0.90), cpos))
			var cr := lerpf(1.6, 0.35, prog_c)
			_skill_root.add_child(_mi(_torus_mesh(cr - 0.12, cr, 24), _mix_fx_mat(rim_c, 0.92), tw(float(reg["x"]), float(reg["y"]), 0.20)))
		elif rat == "cerberus_lunge":
			# 三頭犬【滑模飛掠】三道前衝赤黑爪痕與疾風尾流（移除無意義圓圈！）
			var ang_l: float = float(ract.get("aim", reg["facing"]))
			var lroot := Node3D.new()
			lroot.position = tw(float(reg["x"]), float(reg["y"]), 0.90)
			lroot.rotation.y = PI * 0.5 - ang_l
			_skill_root.add_child(lroot)
			for cx_l in [-0.52, 0.0, 0.52]:
				lroot.add_child(_mi(_box(0.14, 0.16, 2.65), _mix_fx_mat(Color("ef4444") if cx_l == 0.0 else Color("f97316"), 0.88), Vector3(cx_l, 0.05, 0.25)))
			lroot.add_child(_mi(_box(1.18, 0.22, 1.45), _mix_fx_mat(Color("7f1d1d"), 0.56), Vector3(0, -0.05, -0.85)))
		elif rat == "pickup_downed":
			# 攝縛牽人 3D 動畫特效（即時與回放皆清晰可見：腳下金紅收縮鎖環＋昇起的光束束縛帶）
			var prog_pk: float = clampf(float(ract["progress"]) / maxf(float(ract["duration"]), 0.01), 0.0, 1.0)
			var pk_pos := tw(float(reg["x"]), float(reg["y"]), 0.0)
			var pk_r := lerpf(1.75, 0.55, prog_pk)
			_skill_root.add_child(_mi(_torus_mesh(pk_r - 0.16, pk_r, 24), _mix_fx_mat(Color("f59e0b"), 0.92), pk_pos + Vector3(0, 0.18, 0)))
			_skill_root.add_child(_mi(_torus_mesh(0.45, 0.68, 20), _mix_fx_mat(Color("ef4444"), 0.85), pk_pos + Vector3(0, lerpf(0.2, 1.9, prog_pk), 0)))
			var ang_pk := float(reg.get("facing", 0.0))
			var lift_pos := tw(float(reg["x"]) + cos(ang_pk) * 0.65, float(reg["y"]) + sin(ang_pk) * 0.65, lerpf(0.25, 1.85, prog_pk))
			_skill_root.add_child(_mi(_cyl(0.28, 0.12, lerpf(0.3, 1.6, prog_pk), 12), _mix_fx_mat(Color("fbbf24"), 0.62), lift_pos * Vector3(1, 0.5, 1)))
		elif rat == "chair_survivor":
			# 放進封印尖刺 3D 動畫特效（即時與回放皆清晰可見：脈衝赤金鎖環＋垂直壓入尖刺光柱）
			var prog_ch: float = clampf(float(ract["progress"]) / maxf(float(ract["duration"]), 0.01), 0.0, 1.0)
			var best_cx := float(reg["x"])
			var best_cy := float(reg["y"])
			var best_cd := 99.0
			for ch_fx in state.get("chairs", []):
				var dcf := sqrt(pow(float(ch_fx["x"]) - float(reg["x"]), 2.0) + pow(float(ch_fx["y"]) - float(reg["y"]), 2.0))
				if dcf < best_cd:
					best_cd = dcf
					best_cx = float(ch_fx["x"])
					best_cy = float(ch_fx["y"])
			var ch_pos := tw(best_cx, best_cy, 0.0)
			var cr_out := lerpf(1.9, 0.65, prog_ch)
			_skill_root.add_child(_mi(_torus_mesh(cr_out - 0.18, cr_out, 24), _mix_fx_mat(Color("ef4444"), 0.94), ch_pos + Vector3(0, 0.24, 0)))
			_skill_root.add_child(_mi(_torus_mesh(0.60, 0.85, 22), _mix_fx_mat(Color("facc15"), 0.90), ch_pos + Vector3(0, lerpf(2.8, 0.8, prog_ch), 0)))
			_skill_root.add_child(_mi(_cyl(0.55, 0.18, 3.6, 12), _mix_fx_mat(Color("be123c"), 0.34 + 0.32 * prog_ch), ch_pos + Vector3(0, 1.8, 0)))

	# 0.6) 三頭犬【凝視充能】目標鎖定光環（充能中琥珀紅收縮環 → 滿層變鮮紅脈衝鎖定！）
	if viewer in ["regulator", "spectator"] and str(reg.get("char_id", "")) == "cerberus" and reg.get("mark_target", null) != null:
		var m_s := StationRules.get_player(state, str(reg["mark_target"]))
		if not m_s.is_empty() and m_s["state"] in ["healthy", "injured"]:
			var need_m: float = 1.35 if int(reg.get("presence_tier", 0)) >= 2 else 2.15
			var m_ratio: float = clampf(float(reg.get("mark_progress", 0.0)) / need_m, 0.0, 1.0)
			var m_ready: bool = m_ratio >= 0.99
			var g_col := Color("ef4444") if m_ready else Color("f97316")
			var g_rad: float = lerpf(1.75, 0.85, m_ratio) + (0.12 * sin(_t * 14.0) if m_ready else 0.0)
			var gpos := tw(float(m_s["x"]), float(m_s["y"]), 0.20)
			_skill_root.add_child(_mi(_torus_mesh(g_rad - 0.14, g_rad, 24), _mix_fx_mat(g_col, 0.92), gpos))
			if m_ready:
				var glbl := _mk_label("☠ 凝視鎖定！(按Q滑模飛掠)", Color("fca5a5"), 42, 0.0052, 2.9)
				glbl.no_depth_test = true
				glbl.position = tw(float(m_s["x"]), float(m_s["y"]), 2.8)
				_skill_root.add_child(glbl)
	# 0.65) 賢者【遲滯律動牌】減速 30% 光環（即時與回放統一顯示！）
	if float(reg.get("sage_slow_t", 0.0)) > 0.0:
		var sl_pos := tw(float(reg["x"]), float(reg["y"]), 0.25)
		_skill_root.add_child(_mi(_torus_mesh(1.15, 1.38, 28), _mix_fx_mat(Color("38bdf8"), 0.88), sl_pos))
		_skill_root.add_child(_mi(_torus_mesh(0.72, 0.92, 22), _mix_fx_mat(Color("a855f7"), 0.84), sl_pos + Vector3(0, 0.85, 0), Vector3(0.2, _t * 4.0, 0.2)))

	# 0.66) 瞬閃（Blink）輕盈銳利殘影（即時與回放 100% 同步：半透明紫金裂隙環＋細緻閃電軌跡，不擋視野！）
	for bk_e in state.get("blink_fx", []):
		var b_frac: float = clampf(float(bk_e.get("t_left", 0.0)) / maxf(float(bk_e.get("t_max", 0.55)), 0.01), 0.0, 1.0)
		var b_orig := tw(float(bk_e["ox"]), float(bk_e["oy"]), 0.0)
		var b_dest := tw(float(bk_e["dx"]), float(bk_e["dy"]), 0.0)
		_skill_root.add_child(_mi(_cyl(0.28, 0.14, 2.4, 10), _mix_fx_mat(Color("a855f7"), 0.28 * b_frac), b_orig + Vector3(0, 1.2, 0)))
		_skill_root.add_child(_mi(_torus_mesh(0.45, 0.78, 20), _mix_fx_mat(Color("c084fc"), 0.58 * b_frac), b_orig + Vector3(0, 0.18, 0)))
		var bv := (b_dest + Vector3(0, 1.15, 0)) - (b_orig + Vector3(0, 1.15, 0))
		var bl := bv.length()
		if bl > 0.25:
			var b_beam := _mi(_box(0.14, 0.14, bl), _mix_fx_mat(Color("e879f9"), 0.68 * b_frac), (b_orig + b_dest) * 0.5 + Vector3(0, 1.15, 0))
			b_beam.rotation.y = atan2(bv.x, bv.z)
			_skill_root.add_child(b_beam)
			var b_core := _mi(_box(0.06, 0.34, bl * 0.90), _mix_fx_mat(Color("fef08a"), 0.72 * b_frac), (b_orig + b_dest) * 0.5 + Vector3(0, 1.15, 0))
			b_core.rotation.y = b_beam.rotation.y
			_skill_root.add_child(b_core)
		_skill_root.add_child(_mi(_cyl(0.36, 0.16, 2.8, 12), _mix_fx_mat(Color("f0abfc"), 0.30 * b_frac), b_dest + Vector3(0, 1.4, 0)))
		var r_exp := lerpf(2.2, 0.65, b_frac)
		_skill_root.add_child(_mi(_torus_mesh(maxf(0.15, r_exp - 0.10), r_exp, 22), _mix_fx_mat(Color("e879f9"), 0.62 * b_frac), b_dest + Vector3(0, 0.20, 0)))
		_skill_root.add_child(_mi(_torus_mesh(maxf(0.12, r_exp * 0.58 - 0.08), r_exp * 0.58, 18), _mix_fx_mat(Color("fde047"), 0.60 * b_frac), b_dest + Vector3(0, 0.28, 0)))

	# 0.7) 破陣者狀態特效（騎士起盾／揮砍弧刃、活屍埋地土堆 — 即時與回放皆清晰可見！）
	for sv_fx in StationRules.survivor_list(state):
		var svp := tw(float(sv_fx["x"]), float(sv_fx["y"]), 0.0)
		if float(sv_fx.get("shield_t", 0.0)) > 0.0:
			# 騎士舉盾：Fresnel 邊緣發光金盾壁（使用通用能量護盾 Shader，告別塑膠方塊！）
			var ang_sh := float(sv_fx.get("facing", 0.0))
			var sroot := Node3D.new()
			sroot.position = svp + Vector3(0, 1.08, 0)
			sroot.rotation.y = PI * 0.5 - ang_sh
			_skill_root.add_child(sroot)
			sroot.add_child(_mi(_box(1.66, 1.72, 0.14), _fresnel_shield_mat(Color("f59e0b"), 0.85), Vector3(0, 0.0, 0.88)))
			sroot.add_child(_mi(_box(1.22, 1.28, 0.06), _energy_flow_mat(Color("fef08a"), 0.72), Vector3(0, 0.0, 0.96)))
		if float(sv_fx.get("slash_fx_t", 0.0)) > 0.0:
			# 騎士背身劍擊：漸窄流光刀帶 Ribbon Trail（貼合前劈方向！）
			var ang_sl := float(sv_fx.get("slash_aim", sv_fx.get("facing", 0.0)))
			var sl_frac := clampf(float(sv_fx["slash_fx_t"]) / 0.38, 0.0, 1.0)
			var kroot := Node3D.new()
			kroot.position = svp + Vector3(0, 1.15, 0)
			kroot.rotation.y = PI * 0.5 - ang_sl
			_skill_root.add_child(kroot)
			var reach_m := 3.2 * TILE * 0.42
			kroot.add_child(_mi(_make_ribbon_mesh(0.55 * sl_frac + 0.12, reach_m), _energy_flow_mat(Color("fef08a"), 0.92 * sl_frac), Vector3(0.0, 0.0, reach_m * 0.15)))
			kroot.add_child(_mi(_make_ribbon_mesh(0.28 * sl_frac + 0.06, reach_m * 1.12), _energy_flow_mat(Color("f59e0b"), 0.74 * sl_frac), Vector3(0.0, 0.10, reach_m * 0.12)))
		if float(sv_fx.get("gale_dash_t", 0.0)) > 0.0:
			# 風羽行者【旋風突進】：三道漸窄流光疾風拖尾帶 Ribbon Trail！
			var ang_gd := float(sv_fx.get("facing", 0.0))
			var groot := Node3D.new()
			groot.position = svp + Vector3(0, 1.05, 0)
			groot.rotation.y = PI * 0.5 - ang_gd
			_skill_root.add_child(groot)
			groot.add_child(_mi(_make_ribbon_mesh(0.75, 4.2), _energy_flow_mat(Color("22d3ee"), 0.85), Vector3(0.0, 0.0, 0.4), Vector3(0, PI, 0)))
			groot.add_child(_mi(_make_ribbon_mesh(0.42, 3.6), _energy_flow_mat(Color("e0f2fe"), 0.92), Vector3(0.0, 0.12, 0.3), Vector3(0, PI, 0)))
		if bool(sv_fx.get("burrowed", false)):
			_skill_root.add_child(_mi(_cyl(0.55, 1.05, 0.52, 14), _mix_fx_mat(Color("451a03"), 0.90), svp + Vector3(0, 0.26, 0)))
			_skill_root.add_child(_mi(_torus_mesh(0.95, 1.15, 22), _mix_fx_mat(Color("14b8a6"), 0.80), svp + Vector3(0, 0.16, 0)))
		# 化險為夷（搏命 20s 延遲結算護盾）：醒目金環＋浮空倒數提示，避免監管誤以為普攻無效果卡死！
		var og_left: float = float(sv_fx.get("oath_guard_t", 0.0))
		if og_left > 0.05:
			var has_pend: bool = float(sv_fx.get("oath_pending_dmg", 0.0)) > 0.01
			var og_col := Color("ff4d6d") if has_pend else Color("facc15")
			_skill_root.add_child(_mi(_torus_mesh(0.96, 1.24, 24), _mix_fx_mat(og_col, 0.92), svp + Vector3(0, 0.22 + 0.06 * sin(_t * 10.0), 0)))
			_skill_root.add_child(_mi(_torus_mesh(0.76, 0.92, 20), _mix_fx_mat(Color("fde047"), 0.72), svp + Vector3(0, 1.15, 0), Vector3(0.18, _t * 3.0, 0.18)))
			var og_txt := ("🛡 %.0fs!" if has_pend else "🛡 %.0fs") % ceilf(og_left)
			var og_lbl := _mk_label(og_txt, og_col.lightened(0.2), 36, 0.0046, 2.65)
			og_lbl.no_depth_test = true
			og_lbl.position = svp + Vector3(0, 2.75, 0)
			_skill_root.add_child(og_lbl)

	# 1) 波紋司直線波動（1:1 貼合真實傷害半徑 hit_r*2*TILE，絕無動畫碰到人卻沒傷害的誤差！）
	for pr in state.get("projectiles", []):
		var pr_r: float = float(pr.get("hit_r", pr.get("radius", 0.36)))
		var is_lv5: bool = int(pr.get("level", 5 if pr_r >= 0.65 else 3)) >= 5
		var ang_p: float = float(pr.get("aim", atan2(float(pr["vy"]), float(pr["vx"]))))
		var proot := Node3D.new()
		proot.position = tw(float(pr["x"]), float(pr["y"]), 1.05)
		proot.rotation.y = PI * 0.5 - ang_p
		_skill_root.add_child(proot)
		var main_col := Color("f43f5e") if is_lv5 else Color("0ea5e9")
		var edge_col := Color("fde047") if is_lv5 else Color("67e8f9")
		var blade_w: float = pr_r * 2.0 * TILE # 1:1 真實彈道寬度（流光能量 Ribbon 拖尾帶！）
		proot.add_child(_mi(_make_ribbon_mesh(blade_w, 2.2 if is_lv5 else 1.4), _energy_flow_mat(main_col, 0.88), Vector3(0, 0.0, 0.18), Vector3(0, PI, 0)))
		proot.add_child(_mi(_box(blade_w * 0.94, 0.22 if is_lv5 else 0.16, 0.18), _fresnel_shield_mat(edge_col, 0.96), Vector3.ZERO))

	# 2) 波紋司烈波結界陣（告別無聊地板圓圈！預警＝天降星隕光柱鎖定；生效＝螺旋氣勁龍捲＋6 枚翻飛符刃＋地裂波！）
	for zw in state.get("zone_waves", []):
		var is_t2: bool = bool(zw.get("tier2_regress", false))
		var tele_z: float = float(zw.get("telegraph", 0.0))
		var rad: float = float(zw["radius"]) * TILE
		var zroot := Node3D.new()
		zroot.position = tw(float(zw["x"]), float(zw["y"]), 0.0)
		_skill_root.add_child(zroot)
		if tele_z > 0.0:
			var t_frac: float = clampf(1.0 - tele_z / maxf(float(zw.get("telegraph_max", 0.55)), 0.01), 0.0, 1.0)
			# 天降聚能鎖定光柱＋高速收縮金紅十字刃
			zroot.add_child(_mi(_cyl(lerpf(1.6, 0.35, t_frac), lerpf(0.6, 1.2, t_frac), 24.0, 12), _mix_fx_mat(Color("f59e0b"), 0.42 + 0.30 * t_frac), Vector3(0, 12.0, 0)))
			zroot.add_child(_mi(_torus_mesh(rad - 0.18, rad + 0.10, 32), _mix_fx_mat(Color("ef4444"), 0.96), Vector3(0, 0.22, 0)))
			var shr: float = lerpf(rad, 0.5, t_frac)
			zroot.add_child(_mi(_box(shr * 2.0, 0.16, 0.26), _mix_fx_mat(Color("facc15"), 0.94), Vector3(0, 0.30, 0), Vector3(0, _t * 6.0, 0)))
			zroot.add_child(_mi(_box(0.26, 0.16, shr * 2.0), _mix_fx_mat(Color("facc15"), 0.94), Vector3(0, 0.30, 0), Vector3(0, _t * 6.0, 0)))
		else:
			var base_col := Color("9333ea") if is_t2 else Color("0284c7")
			var rim_col := Color("fbbf24") if is_t2 else Color("38bdf8")
			# 中央上升氣旋柱＋6 道螺旋上升斜切氣刃＋地裂脈衝環！
			zroot.add_child(_mi(_cyl(rad * 0.32, rad * 0.18, 6.2, 16), _mix_fx_mat(base_col, 0.24), Vector3(0, 3.1, 0)))
			zroot.add_child(_mi(_torus_mesh(rad - 0.22, rad + 0.08, 32), _mix_fx_mat(rim_col, 0.92), Vector3(0, 0.22, 0)))
			for k in range(6):
				var ka: float = _t * (3.2 if is_t2 else 2.2) + float(k) * (TAU / 6.0)
				var lift_k: float = fmod(_t * 2.8 + float(k) * 0.65, 3.8)
				var r_k: float = rad * (0.48 + 0.42 * (lift_k / 3.8))
				zroot.add_child(_mi(_box(0.22, 1.45, 0.72), _mix_fx_mat(rim_col if k % 2 == 0 else base_col, 0.86), Vector3(cos(ka) * r_k, 0.6 + lift_k, sin(ka) * r_k), Vector3(0.35, -ka, 0.28)))

	# 3) 波紋司爆波（蓄力 8 道立體聚能氣槍內吸 → 引爆 3D 雙層衝擊球殼＋放射尖刺！）
	for bw in state.get("burst_waves", []):
		var r_in: float = float(bw["inner_r"]) * TILE
		var r_out: float = float(bw["outer_r"]) * TILE
		var t_max: float = maxf(float(bw.get("telegraph_max", 0.32)), 0.01)
		var prog_b: float = clampf(1.0 - float(bw["telegraph"]) / t_max, 0.0, 1.0)
		var broot := Node3D.new()
		broot.position = tw(float(bw["x"]), float(bw["y"]), 0.0)
		_skill_root.add_child(broot)
		broot.add_child(_mi(_torus_mesh(r_out - 0.18, r_out + 0.08, 36), _mix_fx_mat(Color("ea580c"), 0.92), Vector3(0, 0.18, 0)))
		broot.add_child(_mi(_torus_mesh(r_in - 0.18, r_in + 0.10, 32), _mix_fx_mat(Color("dc2626"), 0.96), Vector3(0, 0.24, 0)))
		# 8 道從外圈高速向中心聚攏的立體氣勁尖刺！
		var sp_r: float = lerpf(r_out, 0.8, prog_b)
		for sk in range(8):
			var sa: float = float(sk) * (TAU / 8.0) + prog_b * 1.4
			broot.add_child(_mi(_box(0.24, 0.24, 1.65), _mix_fx_mat(Color("facc15"), 0.94), Vector3(cos(sa) * sp_r, 0.85, sin(sa) * sp_r), Vector3(0, PI * 0.5 - sa, 0)))

	# 4) 三頭犬合獵卡位分頭（黑曜赤瞳魔犬首＋雙尖耳＋地面深紅警戒圈）
	for hd in state.get("cerberus_heads", []):
		var hroot := Node3D.new()
		hroot.position = tw(float(hd["x"]), float(hd["y"]), 0.0)
		hroot.rotation.y = PI * 0.5 - float(hd.get("facing", 0.0))
		_skill_root.add_child(hroot)
		var fur_m := _std(Color("2b1218"), 0.55, 0.25, Color("7f1d1d"), 0.6)
		var eye_m := _mix_fx_mat(Color("ef4444"), 0.98)
		hroot.add_child(_mi(_box(0.88, 0.85, 1.05), fur_m, Vector3(0, 0.78, 0)))
		hroot.add_child(_mi(_box(0.56, 0.42, 0.58), fur_m, Vector3(0, 0.62, 0.68))) # 吻部
		hroot.add_child(_mi(_box(0.22, 0.45, 0.22), fur_m, Vector3(-0.32, 1.35, -0.15), Vector3(0, 0, 0.25))) # 左尖耳
		hroot.add_child(_mi(_box(0.22, 0.45, 0.22), fur_m, Vector3(0.32, 1.35, -0.15), Vector3(0, 0, -0.25))) # 右尖耳
		hroot.add_child(_mi(_box(0.18, 0.14, 0.12), eye_m, Vector3(-0.22, 0.92, 0.52)))
		hroot.add_child(_mi(_box(0.18, 0.14, 0.12), eye_m, Vector3(0.22, 0.92, 0.52)))
		var hd_r: float = float(hd.get("radius", 0.72)) * TILE
		hroot.add_child(_mi(_cyl(hd_r, hd_r, 0.06, 24), _mix_fx_mat(Color("dc2626"), 0.22), Vector3(0, 0.08, 0)))
		hroot.add_child(_mi(_torus_mesh(maxf(0.2, hd_r - 0.16), hd_r + 0.06, 28), _mix_fx_mat(Color("ef4444"), 0.86), Vector3(0, 0.14, 0)))

	# 5) 活屍不可破壞死靈法杖（4.8m 巨型靈杖＋16m 沖天翠紫光柱＋脈衝結界圈＋高顯眼穿牆文字，全場一眼看清！）
	for stf in state.get("necro_staffs", []):
		var sp := tw(float(stf["x"]), float(stf["y"]), 0.0)
		var root := Node3D.new()
		root.position = sp
		_skill_root.add_child(root)
		root.add_child(_mi(_cyl(0.16, 0.28, 4.6, 10), _std(Color("1e1b2e"), 0.35, 0.50, Color("7e22ce"), 1.0), Vector3(0, 2.3, 0)))
		root.add_child(_mi(_box(0.82, 0.82, 0.82), _std(Color("10b981"), 0.15, 0.20, Color("34d399"), 2.6), Vector3(0, 4.85, 0), Vector3(_t * 2.5, _t * 3.8, 0)))
		var pr_st: float = 1.9 + 0.35 * sin(_t * 8.0)
		root.add_child(_mi(_cyl(pr_st, pr_st, 0.10, 28), _mix_fx_mat(Color("10b981"), 0.32), Vector3(0, 0.14, 0)))
		root.add_child(_mi(_torus_mesh(pr_st - 0.18, pr_st + 0.12, 28), _mix_fx_mat(Color("a855f7"), 0.96), Vector3(0, 0.24, 0)))
		root.add_child(_mi(_cyl(0.32, 0.55, 16.0, 12), _mix_fx_mat(Color("10b981"), 0.42), Vector3(0, 8.0, 0)))
		var lbl := _mk_label("☠ 死靈法杖 %.1fs\n(不可破壞・自動必救)" % float(stf["t_left"]), Color("34d399"), 52, 0.0068, 6.2)
		lbl.no_depth_test = true
		root.add_child(lbl)

	# 6) 磐岩衛士土堡高台（三層花崗岩六角石柱＋亮金頂緣）
	for b in state.get("bastions", []):
		var broot2 := Node3D.new()
		broot2.position = tw(float(b["x"]), float(b["y"]), 0.0)
		_skill_root.add_child(broot2)
		broot2.add_child(_mi(_cyl(1.48, 1.68, 0.45, 6), _std(Color("475569"), 0.9, 0.08), Vector3(0, 0.22, 0)))
		broot2.add_child(_mi(_cyl(1.22, 1.42, 1.55, 6), _std(Color("92400e"), 0.88, 0.05), Vector3(0, 1.15, 0)))
		broot2.add_child(_mi(_cyl(1.30, 1.28, 0.18, 6), _std(Color("d97706"), 0.65, 0.15, Color("f59e0b"), 0.5), Vector3(0, 1.98, 0)))
		broot2.add_child(_mi(_torus_mesh(1.18, 1.36, 18), _mix_fx_mat(Color("f59e0b"), 0.88), Vector3(0, 2.08, 0)))

	# 6.5) 磐岩衛士【踐踏】持久衝擊波（即時與回放 100% 同步顯示！）
	for sf_e in state.get("stomp_fx", []):
		var sf_frac: float = clampf(float(sf_e.get("t_left", 0.0)) / maxf(float(sf_e.get("t_max", 0.75)), 0.01), 0.0, 1.0)
		var sf_pos := tw(float(sf_e["x"]), float(sf_e["y"]), 0.0)
		var sf_ang: float = float(sf_e.get("ang", 0.0))
		var sf_len: float = float(sf_e.get("len", 2.6)) * TILE
		var prog_sf: float = clampf(1.0 - sf_frac, 0.0, 1.0)
		var lroot_s := Node3D.new()
		lroot_s.position = sf_pos
		lroot_s.rotation.y = -sf_ang
		_skill_root.add_child(lroot_s)
		# 直線 3 身位地裂波軌跡＋沿線滾動破土岩刺
		lroot_s.add_child(_mi(_box(sf_len, 0.10, 1.9 * TILE * 0.48), _mix_fx_mat(Color("d97706"), 0.55 * sf_frac), Vector3(sf_len * 0.5, 0.10, 0)))
		lroot_s.add_child(_mi(_box(sf_len, 0.14, 0.28), _mix_fx_mat(Color("fde047"), 0.90 * sf_frac), Vector3(sf_len * 0.5, 0.16, 0)))
		for rk in range(5):
			var dist_k: float = lerpf(0.6, sf_len, float(rk + 1) / 5.0)
			var vis_k: float = clampf(1.0 - absf(prog_sf - float(rk) / 5.0) * 2.2, 0.25, 1.0)
			lroot_s.add_child(_mi(_box(0.45, (1.45 * vis_k) * sf_frac + 0.18, 0.45), _std(Color("92400e"), 0.85, 0.08, Color("f59e0b"), 0.5), Vector3(dist_k, 0.65 * vis_k * sf_frac, 0)))

	# 7) 空間裂隙（地窖）：修 2 機顯現暗紫封印裂口 → 僅剩 1 人時敞開青紫旋渦傳送口！
	var h_d: Dictionary = state.get("hatch", {})
	var h_st: String = str(h_d.get("state", "hidden"))
	if not h_d.is_empty() and h_st != "hidden":
		var hroot := Node3D.new()
		hroot.position = tw(float(h_d["x"]), float(h_d["y"]), 0.0)
		_skill_root.add_child(hroot)
		if h_st == "closed":
			hroot.add_child(_mi(_box(2.1, 0.14, 2.1), _std(Color("1e1b2e"), 0.65, 0.45, Color("6d28d9"), 0.45), Vector3(0, 0.08, 0), Vector3(0, PI * 0.25, 0)))
			hroot.add_child(_mi(_torus_mesh(1.05, 1.22, 20), _mix_fx_mat(Color("7c3aed"), 0.72), Vector3(0, 0.18, 0)))
			var hlbl_c := _mk_label("裂隙（未敞開）", Color("c4b5fd"), 36, 0.0046, 1.65)
			hroot.add_child(hlbl_c)
		elif h_st == "open":
			hroot.add_child(_mi(_cyl(1.35, 1.35, 0.12, 24), _mix_fx_mat(Color("22d3ee"), 0.68), Vector3(0, 0.12, 0)))
			hroot.add_child(_mi(_torus_mesh(1.22, 1.48, 28), _mix_fx_mat(Color("a855f7"), 0.96), Vector3(0, 0.22, 0), Vector3(0, _t * 3.5, 0)))
			hroot.add_child(_mi(_cyl(0.45, 0.95, 9.5, 14), _mix_fx_mat(Color("38bdf8"), 0.34), Vector3(0, 4.8, 0)))
			var hlbl_o := _mk_label("★ 裂隙已敞開！躍入撤離 ★", Color("67e8f9"), 44, 0.0056, 2.45)
			hlbl_o.no_depth_test = true
			hroot.add_child(hlbl_o)

	# 8) 輔助特質【虛空傳送】1.6s 雙端預警特效（起點紫晶旋渦上衝＋終點 18m 猩紫沖天光柱＋高速收縮倒數環！）
	for tp_e in state.get("teleports", []):
		var t_max_p: float = maxf(float(tp_e.get("t_max", 1.6)), 0.05)
		var t_left_p: float = clampf(float(tp_e.get("t_left", 0.0)), 0.0, t_max_p)
		var frac_p: float = clampf(1.0 - t_left_p / t_max_p, 0.0, 1.0)
		var o_pos := tw(float(tp_e["ox"]), float(tp_e["oy"]), 0.0)
		var d_pos := tw(float(tp_e["dx"]), float(tp_e["dy"]), 0.0)
		# 起點：暗紫聚能光柱＋4 枚旋轉晶刃
		var oroot := Node3D.new()
		oroot.position = o_pos
		_skill_root.add_child(oroot)
		oroot.add_child(_mi(_cyl(lerpf(1.3, 0.35, frac_p), lerpf(0.8, 0.25, frac_p), 8.5, 14), _mix_fx_mat(Color("a855f7"), 0.38 + 0.32 * frac_p), Vector3(0, 4.25, 0)))
		oroot.add_child(_mi(_torus_mesh(1.35, 1.62, 24), _mix_fx_mat(Color("c084fc"), 0.92), Vector3(0, 0.22 + frac_p * 2.2, 0), Vector3(0, _t * 5.0, 0)))
		for ok in range(4):
			var oa: float = _t * 4.8 + float(ok) * (TAU * 0.25)
			var rr_o: float = lerpf(1.65, 0.55, frac_p)
			oroot.add_child(_mi(_box(0.24, 0.72, 0.24), _mix_fx_mat(Color("f0abfc"), 0.94), Vector3(cos(oa) * rr_o, 1.2 + frac_p * 2.0, sin(oa) * rr_o), Vector3(0.4, -oa, 0.3)))
		# 終點（全圖明顯預警！）：18m 沖天猩紫信標光柱＋雙層符文陣＋高速內縮倒數環
		var droot := Node3D.new()
		droot.position = d_pos
		_skill_root.add_child(droot)
		droot.add_child(_mi(_cyl(lerpf(1.8, 0.55, frac_p), lerpf(0.9, 1.4, frac_p), 18.0, 16), _mix_fx_mat(Color("dc2626"), 0.34 + 0.36 * frac_p), Vector3(0, 9.0, 0)))
		droot.add_child(_mi(_torus_mesh(2.6, 2.95, 32), _mix_fx_mat(Color("a855f7"), 0.94), Vector3(0, 0.20, 0), Vector3(0, -_t * 3.5, 0)))
		var sh_r: float = lerpf(3.2, 0.75, frac_p)
		droot.add_child(_mi(_torus_mesh(sh_r - 0.16, sh_r + 0.14, 28), _mix_fx_mat(Color("f43f5e"), 0.98), Vector3(0, 0.28, 0)))
		droot.add_child(_mi(_box(sh_r * 1.9, 0.14, 0.22), _mix_fx_mat(Color("fde047"), 0.88), Vector3(0, 0.34, 0), Vector3(0, _t * 6.5, 0)))
		droot.add_child(_mi(_box(0.22, 0.14, sh_r * 1.9), _mix_fx_mat(Color("fde047"), 0.88), Vector3(0, 0.34, 0), Vector3(0, _t * 6.5, 0)))
		var tplbl := _mk_label("⚠ 虛空傳送降臨 %.1fs" % t_left_p, Color("f43f5e"), 52, 0.0066, 6.0)
		tplbl.no_depth_test = true
		droot.add_child(tplbl)

func spawn_burst_explosion(pos: Vector3) -> void:
	spawn_ring(pos + Vector3(0, 0.20, 0), Color("dc2626"), 0.8, 2.6 * TILE, 0.52, false)
	spawn_ring(pos + Vector3(0, 0.14, 0), Color("ea580c"), 1.6, 5.0 * TILE, 0.62, false)
	var dome := SphereMesh.new()
	dome.radius = 1.0
	dome.height = 1.4
	dome.radial_segments = 16
	dome.rings = 8
	var dmat := _fresnel_shield_mat(Color("ef4444"), 0.72)
	var dmi := _mi(dome, dmat, pos + Vector3(0, 0.35, 0))
	_fx_root.add_child(dmi)
	_fx.append({"kind": "ring", "node": dmi, "mat": null, "t": 0.0, "life": 0.42, "r0": 0.9, "r1": 2.05 * TILE})
	spawn_particles(pos + Vector3(0, 0.8, 0), Color("facc15"), 36, 12.0, 0.52, 0.20)
	spawn_particles(pos + Vector3(0, 0.6, 0), Color("dc2626"), 28, 9.5, 0.46, 0.24)

func spawn_stomp_wave(pos: Vector3) -> void:
	spawn_particles(pos + Vector3(0, 0.3, 0), Color("d6b48c"), 24, 6.2, 0.55, 0.28)
	spawn_particles(pos + Vector3(0, 0.35, 0), Color("f59e0b"), 18, 7.8, 0.44, 0.18)

func spawn_blink_fx(from_pos: Vector3, to_pos: Vector3) -> void:
	# 【瞬閃 Blink】流光紫晶殘影＋粒子裂隙
	var f_p := from_pos + Vector3(0.0, 1.35, 0.0)
	var t_p := to_pos + Vector3(0.0, 1.35, 0.0)
	var delta_v := t_p - f_p
	var dist_b := delta_v.length()
	if dist_b > 0.3:
		var beam_mat := _energy_flow_mat(Color("c084fc"), 0.88)
		var beam := _mi(_make_ribbon_mesh(0.55, dist_b), beam_mat, f_p)
		beam.rotation.y = atan2(delta_v.x, delta_v.z)
		_fx_root.add_child(beam)
		_fx.append({"kind": "fade", "node": beam, "mat": null, "t": 0.0, "life": 0.48, "a0": 0.88})
	spawn_particles(from_pos + Vector3(0, 1.0, 0), Color("a855f7"), 20, 6.5, 0.42, 0.14)
	spawn_particles(to_pos + Vector3(0, 1.0, 0), Color("e879f9"), 28, 8.2, 0.46, 0.16)

func spawn_teleport_fx(from_pos: Vector3, to_pos: Vector3) -> void:
	spawn_particles(from_pos + Vector3(0, 1.2, 0), Color("a855f7"), 30, 8.5, 0.55, 0.18)
	spawn_particles(to_pos + Vector3(0, 1.2, 0), Color("f43f5e"), 36, 10.5, 0.62, 0.22)
	spawn_ring(to_pos + Vector3(0, 0.22, 0), Color("a855f7"), 0.8, 5.4, 0.55, false)

func spawn_pallet_slam(pos: Vector3) -> void:
	spawn_particles(pos + Vector3(0, 0.25, 0), Color("d6d3d1"), 20, 5.2, 0.48, 0.26)

func spawn_pallet_shatter(pos: Vector3) -> void:
	spawn_particles(pos + Vector3(0, 0.6, 0), Color("b45309"), 28, 8.5, 0.62, 0.22)
	spawn_particles(pos + Vector3(0, 0.4, 0), Color("fde68a"), 14, 6.0, 0.42, 0.14)

# =====================================================================
# 3 支通用程式化 Shader ＋ 漸窄 Ribbon 拖尾網格 ＋ GPUParticles3D 爆發！
# =====================================================================
var _flow_shader: Shader = null
var _shield_shader: Shader = null
var _flow_cache: Dictionary = {}
var _shield_cache: Dictionary = {}
var _particle_mesh: QuadMesh = null

func _energy_flow_mat(col: Color, alpha: float = 0.85) -> ShaderMaterial:
	var key := "%s_%d" % [col.to_html(false), int(round(alpha * 20.0))]
	if _flow_cache.has(key):
		return _flow_cache[key]
	if _flow_shader == null:
		_flow_shader = Shader.new()
		_flow_shader.code = """
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never;
uniform vec4 tint : source_color = vec4(0.3, 0.85, 1.0, 0.85);
void fragment() {
	float scroll = sin(UV.y * 18.0 - TIME * 14.0) * 0.5 + 0.5;
	float edge = sin(UV.x * 3.14159);
	float tail = clamp(1.0 - UV.y, 0.0, 1.0);
	ALBEDO = mix(tint.rgb, vec3(1.0), scroll * 0.35 * tail);
	ALPHA = tint.a * pow(edge, 0.7) * (0.35 + 0.65 * tail) * (0.72 + 0.28 * scroll);
}
"""
	var sm := ShaderMaterial.new()
	sm.shader = _flow_shader
	sm.set_shader_parameter("tint", Color(col.r, col.g, col.b, alpha))
	_flow_cache[key] = sm
	return sm

func _fresnel_shield_mat(col: Color, alpha: float = 0.82) -> ShaderMaterial:
	var key := "%s_%d" % [col.to_html(false), int(round(alpha * 20.0))]
	if _shield_cache.has(key):
		return _shield_cache[key]
	if _shield_shader == null:
		_shield_shader = Shader.new()
		_shield_shader.code = """
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never;
uniform vec4 tint : source_color = vec4(1.0, 0.78, 0.2, 0.85);
void fragment() {
	float ndv = abs(dot(NORMAL, VIEW));
	float fres = pow(clamp(1.0 - ndv, 0.0, 1.0), 2.0);
	float pulse = 0.82 + 0.18 * sin(TIME * 8.0);
	ALBEDO = mix(tint.rgb, vec3(1.0), fres * 0.55);
	ALPHA = tint.a * clamp(0.28 + fres * 0.95, 0.0, 1.0) * pulse;
}
"""
	var sm := ShaderMaterial.new()
	sm.shader = _shield_shader
	sm.set_shader_parameter("tint", Color(col.r, col.g, col.b, alpha))
	_shield_cache[key] = sm
	return sm

func _make_ribbon_mesh(width: float, length: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hw := width * 0.5
	var segs := 6
	for i in range(segs):
		var t0 := float(i) / float(segs)
		var t1 := float(i + 1) / float(segs)
		var w0 := hw * lerpf(1.0, 0.18, t0)
		var w1 := hw * lerpf(1.0, 0.18, t1)
		var z0 := t0 * length
		var z1 := t1 * length
		st.set_uv(Vector2(0.0, t0)); st.add_vertex(Vector3(-w0, 0.0, z0))
		st.set_uv(Vector2(1.0, t0)); st.add_vertex(Vector3(w0, 0.0, z0))
		st.set_uv(Vector2(1.0, t1)); st.add_vertex(Vector3(w1, 0.0, z1))
		st.set_uv(Vector2(0.0, t0)); st.add_vertex(Vector3(-w0, 0.0, z0))
		st.set_uv(Vector2(1.0, t1)); st.add_vertex(Vector3(w1, 0.0, z1))
		st.set_uv(Vector2(0.0, t1)); st.add_vertex(Vector3(-w1, 0.0, z1))
	st.generate_normals()
	return st.commit()

func spawn_particles(pos: Vector3, col: Color, count: int = 22, speed: float = 8.0, life: float = 0.42, psize: float = 0.16) -> void:
	if _fx.size() > 96:
		return
	var gp := GPUParticles3D.new()
	gp.position = pos
	gp.amount = count
	gp.lifetime = life
	gp.one_shot = true
	gp.explosiveness = 0.92
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 115.0
	pm.initial_velocity_min = speed * 0.45
	pm.initial_velocity_max = speed
	pm.gravity = Vector3(0, -14.0, 0)
	pm.damping_min = 2.0
	pm.damping_max = 4.5
	pm.scale_min = 0.65
	pm.scale_max = 1.25
	pm.color = col
	gp.process_material = pm
	if _particle_mesh == null:
		_particle_mesh = QuadMesh.new()
		_particle_mesh.size = Vector2(1.0, 1.0)
	var pmat := StandardMaterial3D.new()
	pmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pmat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	pmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pmat.albedo_color = col
	pmat.emission_enabled = true
	pmat.emission = col
	pmat.emission_energy_multiplier = 1.8
	var qm := QuadMesh.new()
	qm.size = Vector2(psize, psize)
	qm.material = pmat
	gp.draw_pass_1 = qm
	gp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fx_root.add_child(gp)
	gp.emitting = true
	_fx.append({"kind": "gpu_fx", "node": gp, "mat": null, "t": 0.0, "life": life + 0.25})

var _dust_mesh: SphereMesh = null

func spawn_dust(pos: Vector3, color: Color, r0: float = 0.22, dur: float = 0.40) -> void:
	if _fx.size() > 64:
		return
	if _dust_mesh == null:
		_dust_mesh = SphereMesh.new()
		_dust_mesh.radius = 1.0
		_dust_mesh.height = 1.6
		_dust_mesh.radial_segments = 6
		_dust_mesh.rings = 4
	var mat := _fx_mat(color, 0.42, false)
	var mi := _mi(_dust_mesh, mat, pos)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.scale = Vector3.ONE * r0
	_fx_root.add_child(mi)
	_fx.append({"kind": "dust", "node": mi, "mat": mat, "t": 0.0, "life": dur, "r0": r0, "r1": r0 * 2.4, "base_y": pos.y})

func spawn_debris(pos: Vector3, vel: Vector3, color: Color, sz: Vector3, dur: float = 0.55) -> void:
	if _fx.size() > 110:
		return
	var mat := _std(color, 0.65, 0.15, color, 0.35)
	var mi := _mi(_box(sz.x, sz.y, sz.z), mat, pos)
	_fx_root.add_child(mi)
	_fx.append({"kind": "debris", "node": mi, "mat": mat, "t": 0.0, "life": dur, "vel": vel})

func on_wave_release() -> void:
	var av: ActorView = actors.get("R", null)
	if av != null:
		av.play_wave_release()

func on_regulator_attack(state: Dictionary) -> void:
	var reg: Dictionary = StationRules.regulator_of(state)
	var av: ActorView = actors.get("R", null)
	if av != null and av.visible:
		av.play_oneshot("1H_Melee_Attack_Slice_Diagonal", 2.2)
	var pos := tw(reg["x"], reg["y"], 0.0)
	var ang: float = float(reg.get("facing", 0.0))
	var cid: String = str(reg.get("char_id", "wave_warden"))
	spawn_attack_slash(pos, ang, cid)

func spawn_attack_slash(pos: Vector3, facing: float, char_id: String) -> void:
	# 超明確 3D 實體普攻揮砍弧光／三頭犬爪咬特效（玩家與觀眾每一刀都看得一清二楚！）
	var root := Node3D.new()
	root.position = pos + Vector3(0.0, 1.35, 0.0)
	root.rotation.y = PI * 0.5 - facing
	_fx_root.add_child(root)
	var is_cerb: bool = (char_id == "cerberus")
	var col_main := Color("ff2e4c") if is_cerb else Color("38bdf8")
	var col_edge := Color("fca5a5") if is_cerb else Color("fde047")
	var mat_m := _fx_mat(col_main, 0.92, false)
	var mat_e := _fx_mat(col_edge, 0.96, false)
	if is_cerb:
		# 三頭犬：三道平行猩紅利爪撕裂弧光！
		for k in [-1, 0, 1]:
			var claw := _mi(_box(0.18, 0.14, 2.35), mat_m, Vector3(float(k) * 0.42, float(k) * 0.12, 1.65), Vector3(0.0, float(k) * 0.18, 0.0))
			root.add_child(claw)
		root.add_child(_mi(_box(1.55, 0.10, 0.32), mat_e, Vector3(0.0, 0.0, 2.25)))
	else:
		# 波紋司（東方劍客）：橫掃半月青金劍氣斬痕！
		root.add_child(_mi(_box(2.85, 0.12, 0.38), mat_m, Vector3(0.0, 0.0, 1.85), Vector3(0.0, 0.0, -0.18)))
		root.add_child(_mi(_box(1.45, 0.10, 0.24), mat_e, Vector3(-1.15, 0.18, 1.45), Vector3(0.0, 0.58, -0.18)))
		root.add_child(_mi(_box(1.45, 0.10, 0.24), mat_e, Vector3(1.15, -0.18, 1.45), Vector3(0.0, -0.58, -0.18)))
	_fx.append({"kind": "slash", "node": root, "mat": mat_m, "mat2": mat_e, "t": 0.0, "life": 0.26, "base_yaw": root.rotation.y})

func spawn_ring(pos: Vector3, color: Color, r0: float, r1: float, dur: float = 0.5, additive: bool = false) -> void:
	var mi := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.85
	tm.outer_radius = 1.0
	mi.mesh = tm
	var mat := _fx_mat(color, 0.92, additive)
	mi.material_override = mat
	_fx_root.add_child(mi)
	mi.position = pos
	mi.scale = Vector3(r0, 1.0, r0)
	_fx.append({"kind": "ring", "node": mi, "mat": mat, "t": 0.0, "life": dur, "r0": r0, "r1": r1})

func spawn_float(text: String, pos: Vector3, color: Color) -> void:
	var l := Label3D.new()
	l.text = text
	l.font = UiKit.font_bold
	l.font_size = 52
	l.pixel_size = 0.0042
	l.modulate = color
	l.outline_modulate = Color(0.05, 0.05, 0.06, 0.95)
	l.outline_size = 16
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.shaded = false
	_fx_root.add_child(l)
	l.position = pos + Vector3(0, 2.1, 0)
	_fx.append({"kind": "float", "node": l, "t": 0.0, "life": 1.2, "base_y": pos.y + 2.1})

func tick_fx(delta: float) -> void:
	var i := _fx.size() - 1
	while i >= 0:
		var f: Dictionary = _fx[i]
		f["t"] = float(f["t"]) + delta
		var k := clampf(float(f["t"]) / float(f["life"]), 0.0, 1.0)
		var node = f["node"]
		if is_instance_valid(node):
			if f["kind"] == "ring":
				var r := lerpf(float(f["r0"]), float(f["r1"]), 1.0 - (1.0 - k) * (1.0 - k))
				node.scale = Vector3(r, 1.0, r)
				if f["mat"] != null:
					var c: Color = f["mat"].albedo_color
					f["mat"].albedo_color = Color(c.r, c.g, c.b, (1.0 - k) * 0.9)
			elif f["kind"] == "dust":
				var rd := lerpf(float(f["r0"]), float(f["r1"]), k)
				node.scale = Vector3(rd, rd * 0.72, rd)
				node.position.y = float(f["base_y"]) + k * 0.55
				var cd: Color = f["mat"].albedo_color
				f["mat"].albedo_color = Color(cd.r, cd.g, cd.b, (1.0 - k) * 0.46)
			elif f["kind"] == "debris":
				var v: Vector3 = f["vel"]
				node.position += v * delta
				v.y -= 16.0 * delta
				f["vel"] = v
				node.rotation += Vector3(6.5, 8.2, 5.0) * delta
				var s_deb: float = maxf(0.05, 1.0 - k * 0.75)
				node.scale = Vector3.ONE * s_deb
			elif f["kind"] == "slash":
				var sw: float = lerpf(-0.65, 0.65, clampf(k * 1.4, 0.0, 1.0))
				node.rotation.y = float(f["base_yaw"]) + sw
				var sc_s: float = lerpf(0.75, 1.25, k)
				node.scale = Vector3(sc_s, 1.0, sc_s)
				var a_s: float = clampf((1.0 - k) * 1.15, 0.0, 0.95)
				var c_s1: Color = f["mat"].albedo_color
				f["mat"].albedo_color = Color(c_s1.r, c_s1.g, c_s1.b, a_s)
				if f.has("mat2"):
					var c_s2: Color = f["mat2"].albedo_color
					f["mat2"].albedo_color = Color(c_s2.r, c_s2.g, c_s2.b, a_s)
			elif f["kind"] == "fade":
				if f["mat"] != null:
					var c_f: Color = f["mat"].albedo_color
					f["mat"].albedo_color = Color(c_f.r, c_f.g, c_f.b, (1.0 - k) * float(f.get("a0", 0.9)))
			elif f["kind"] == "gpu_fx":
				pass
			elif f["kind"] == "float":
				node.position.y = float(f["base_y"]) + k * 1.3
				var c2: Color = node.modulate
				node.modulate = Color(c2.r, c2.g, c2.b, clampf((1.0 - k) * 2.0, 0.0, 1.0))
		if k >= 1.0:
			if is_instance_valid(node):
				node.queue_free()
			_fx.remove_at(i)
		i -= 1

func head_pos(x: float, y: float, h: float = 1.6) -> Vector3:
	return tw(x, y, h)
