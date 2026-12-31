class_name ActorView
extends Node3D
## 單一角色的 3D 呈現（《黑夜君臨》冷月哥德暗黑奇幻風）：
## - 依實際出戰角色 char_id 動態載入模型骨架、暗黑金屬／冷藍披風染色與專屬 3D 辨識配件！
## - 波紋司：午夜靛藍長袍＋背後懸浮旋轉氣功符文環
## - 三頭犬：黑曜巨甲＋三叉猩紅雙角與赤瞳獸肩（對標黑夜君臨重甲雙角輪廓）
## - 活屍：蒼灰幽影兜帽＋背後懸浮翠紫死靈法杖
## - 磐岩衛士：寒鐵白銀重甲肩鎧＋厚重盾衛脊飾
## - 騎士：深藍銀甲（追蹤者風格）＋翼盔羽飾＋背負大劍與圓盾
## - 基礎破陣者：暗靛鱗甲披風＋夜巡微光腰燈
## - 風羽行者：青色旋風羽翼三層羽片＋腰後風羽尾飾（高機動牽制位）
## - 賢者：紫金浮空法典＋腦後智環光輪＋深紫披巾（解印／冷卻調度位）

const ROLE_VISUALS := {
	"wave_warden": {"file": "wave_warden", "scale": 1.24, "tint": Color("38bdf8"), "tint_a": 0.0, "ring": 0.50, "label_y": 2.96},
	"cerberus": {"file": "cerberus", "scale": 1.22, "tint": Color("ef4444"), "tint_a": 0.0, "ring": 0.52, "label_y": 2.92},
	"revenant": {"file": "Skeleton_Mage", "scale": 0.60, "tint": Color("34d399"), "tint_a": 0.11, "ring": 0.42, "label_y": 1.82},
	"rockwall_guardian": {"file": "Barbarian", "scale": 0.65, "tint": Color("cbd5e1"), "tint_a": 0.10, "ring": 0.44, "label_y": 1.86},
	"knight": {"file": "Knight", "scale": 0.62, "tint": Color("60a5fa"), "tint_a": 0.10, "ring": 0.43, "label_y": 1.84},
	"base_runner": {"file": "Rogue", "scale": 0.62, "tint": Color("a5b4fc"), "tint_a": 0.08, "ring": 0.42, "label_y": 1.80},
	"gale_feather": {"file": "Rogue", "scale": 0.62, "tint": Color("22d3ee"), "tint_a": 0.15, "ring": 0.42, "label_y": 1.80},
	"sage": {"file": "Mage", "scale": 0.62, "tint": Color("a78bfa"), "tint_a": 0.14, "ring": 0.43, "label_y": 1.86},
	"ascetic": {"file": "Barbarian", "scale": 0.61, "tint": Color("eab308"), "tint_a": 0.12, "ring": 0.42, "label_y": 1.84}
}

const DEFAULT_ROLE_BY_ID := {
	"R": "wave_warden",
	"S1": "revenant",
	"S2": "rockwall_guardian",
	"S3": "knight",
	"S4": "base_runner"
}

var actor_id := ""
var char_role := ""
var id_color := Color.WHITE
var model: Node3D
var acc_root: Node3D
var ap: AnimationPlayer
var ring: MeshInstance3D
var ring_mat: StandardMaterial3D
var label: Label3D
var ring_radius := 0.52

var _cur := ""
var _oneshot := 0.0
var _step_phase := 0.0
var _wave_release_t := 0.0
var _run_rate := 1.0
var _atk_t := 0.0
var _atk_dur := 0.36
var _t := 0.0
var _last_pos := Vector3.ZERO
var _has_last := false
var _target_yaw := 0.0
var _yaw_init := false
var _downed := false
var _bleed_pulse := 0.0
var _label_base := ""
var _label_text := ""
var _act_phase := 0.0
var _cerb_heads: Array = []
var _cerb_rest: Array = []
var _stomp_t := 0.0
var _stomp_dur := 0.42

func setup(id: String, display_name: String) -> void:
	actor_id = id
	id_color = UiKit.side_color(id)
	_label_base = display_name

	model = Node3D.new()
	model.name = "Model"
	add_child(model)

	# 腳底符文光環
	ring = MeshInstance3D.new()
	ring.name = "Ring"
	var torus := TorusMesh.new()
	torus.inner_radius = 0.42
	torus.outer_radius = 0.54
	torus.rings = 36
	torus.ring_segments = 6
	ring.mesh = torus
	ring_mat = StandardMaterial3D.new()
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	ring_mat.albedo_color = Color(id_color.r, id_color.g, id_color.b, 0.85)
	ring_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	ring.material_override = ring_mat
	ring.position = Vector3(0, 0.06, 0)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ring)

	# 名牌
	label = Label3D.new()
	label.name = "NameTag"
	label.font = UiKit.font_bold
	label.font_size = 44
	label.pixel_size = 0.0025
	label.modulate = id_color.lightened(0.25)
	label.outline_modulate = Color(0.01, 0.02, 0.04, 0.96)
	label.outline_size = 16
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = false
	label.shaded = false
	label.position = Vector3(0, 2.15, 0)
	label.render_priority = 5
	add_child(label)
	label.text = display_name

	set_char_role(str(DEFAULT_ROLE_BY_ID.get(id, "base_runner")))

func set_char_role(role_id: String) -> void:
	var target_role: String = role_id if ROLE_VISUALS.has(role_id) else str(DEFAULT_ROLE_BY_ID.get(actor_id, "base_runner"))
	if target_role == char_role and model != null and model.get_child_count() > 0:
		return
	char_role = target_role
	var def: Dictionary = ROLE_VISUALS[target_role]
	ring_radius = float(def["ring"])
	if ring != null:
		var tm := TorusMesh.new()
		tm.inner_radius = ring_radius * 0.80
		tm.outer_radius = ring_radius
		tm.rings = 36
		tm.ring_segments = 6
		ring.mesh = tm
	if label != null:
		var label_height_mul := 1.18 if target_role in ["cerberus", "wave_warden"] else 1.15
		label.position = Vector3(0, float(def["label_y"]) * label_height_mul, 0)

	# 清除舊模型並重建對應角色骨架＋暗黑奇幻輪廓配件
	for ch in model.get_children():
		ch.queue_free()
	ap = null
	_cur = ""
	_cerb_heads.clear()
	_cerb_rest.clear()

	var packed: PackedScene
	var motion_path := "res://assets/characters/wave_warden_motion_v02.glb"
	if target_role == "wave_warden" and ResourceLoader.exists(motion_path):
		packed = load(motion_path) as PackedScene
	if packed == null:
		packed = load("res://assets/characters/%s.glb" % def["file"]) as PackedScene
	if packed != null:
		var inst := packed.instantiate() as Node3D
		var sc_a: float = float(def["scale"])
		# 人物整體修長纖細（XZ 縮為 0.82 倍，拉出黑環／第五人格高挑剪影比例！）
		var height_mul := 1.18 if target_role in ["cerberus", "wave_warden"] else 1.15
		inst.scale = Vector3(sc_a * 0.82, sc_a * height_mul, sc_a * 0.82)
		model.add_child(inst)
		var aps := inst.find_children("*", "AnimationPlayer", true, false)
		if aps.size() > 0:
			ap = aps[0] as AnimationPlayer
			ap.playback_default_blend_time = 0.12
		# 綁定三頭犬三個獨立頭顱節點（普攻三首齊咬／零階飛掠單首前撲！）
		if target_role == "cerberus":
			for hname in ["Head_Center", "Head_Left", "Head_Right"]:
				var hnodes := inst.find_children(hname, "Node3D", true, false)
				if hnodes.size() > 0:
					var hn := hnodes[0] as Node3D
					_cerb_heads.append(hn)
					_cerb_rest.append(hn.position)
		# 黑夜君臨冷月微光染色覆蓋（保有金屬質感與暗夜輪廓辨識度）
		var tcol: Color = def["tint"]
		var ta: float = float(def["tint_a"])
		var ov: StandardMaterial3D = null
		if ta > 0.001:
			ov = StandardMaterial3D.new()
			ov.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			ov.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			ov.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
			ov.albedo_color = Color(tcol.r, tcol.g, tcol.b, ta)
			ov.cull_mode = BaseMaterial3D.CULL_DISABLED
		for mi in inst.find_children("*", "MeshInstance3D", true, false):
			var m3 := mi as MeshInstance3D
			if ov != null:
				m3.material_overlay = ov
			m3.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON

	acc_root = Node3D.new()
	acc_root.name = "RoleAccessories"
	model.add_child(acc_root)
	_build_role_accessories(target_role)
	_play("Idle", 1.0)

func _m_std(col: Color, rough: float = 0.45, metal: float = 0.65, emis: Color = Color.BLACK, eng: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	if eng > 0.0:
		m.emission_enabled = true
		m.emission = emis
		m.emission_energy_multiplier = eng
	return m

func _add_part(mesh: Mesh, mat: Material, pos: Vector3, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	acc_root.add_child(mi)
	return mi

func _build_role_accessories(role_id: String) -> void:
	var iron_mat := _m_std(Color("26303d"), 0.35, 0.85)
	var silver_mat := _m_std(Color("cbd5e1"), 0.28, 0.88)
	var obsidian_mat := _m_std(Color("16121d"), 0.42, 0.65)
	var navy_cloth := _m_std(Color("1d3557"), 0.78, 0.10)

	if role_id == "wave_warden" or role_id == "cerberus":
		return # 波紋司（東方俠客斗笠劍仙）與三頭犬已使用 Blender 專屬高精模型！
	elif role_id == "revenant":
		# 活屍（黑環暗黑死靈風）：破舊黑曜長披風＋肋骨護胸＋背後斜背幽冥死靈法杖
		var tattered := _m_std(Color("161a24"), 0.88, 0.08)
		var necro_glow := _m_std(Color("059669"), 0.18, 0.20, Color("34d399"), 2.2)
		_add_part(BoxMesh.new(), tattered, Vector3(0, 0.92, -0.28), Vector3(0.16, 0, 0)).scale = Vector3(0.66, 1.12, 0.06)
		var rod := CylinderMesh.new(); rod.top_radius = 0.04; rod.bottom_radius = 0.05; rod.height = 1.72; rod.radial_segments = 8
		var gem := BoxMesh.new(); gem.size = Vector3(0.22, 0.28, 0.22)
		_add_part(rod, obsidian_mat, Vector3(0.14, 1.24, -0.32), Vector3(0, 0, -0.28))
		_add_part(gem, necro_glow, Vector3(0.38, 2.00, -0.32), Vector3(0.4, 0.6, 0.2))
	elif role_id == "rockwall_guardian":
		# 磐岩衛士（黑環重甲堡壘風）：雙角鐵盔＋厚重寒鐵白銀肩甲＋背負巨型塔盾
		var pauldron := BoxMesh.new(); pauldron.size = Vector3(0.38, 0.30, 0.44)
		_add_part(pauldron, silver_mat, Vector3(-0.48, 1.48, 0.0), Vector3(0, 0, 0.24))
		_add_part(pauldron, silver_mat, Vector3(0.48, 1.48, 0.0), Vector3(0, 0, -0.24))
		var horn := CylinderMesh.new(); horn.top_radius = 0.015; horn.bottom_radius = 0.06; horn.height = 0.36; horn.radial_segments = 6
		_add_part(horn, silver_mat, Vector3(-0.22, 1.88, 0.04), Vector3(0.25, 0, 0.55))
		_add_part(horn, silver_mat, Vector3(0.22, 1.88, 0.04), Vector3(0.25, 0, -0.55))
		var shield := BoxMesh.new(); shield.size = Vector3(0.76, 1.06, 0.14)
		_add_part(shield, iron_mat, Vector3(0, 1.06, -0.36), Vector3(0.12, 0, 0))
		var trim := BoxMesh.new(); trim.size = Vector3(0.16, 0.88, 0.16)
		_add_part(trim, silver_mat, Vector3(0, 1.06, -0.38), Vector3(0.12, 0, 0))
	elif role_id == "knight":
		# 騎士（對標黑夜君臨追蹤者 Wylder）：翼盔雙羽＋深靛破披風＋背負巨型銀鋒大劍
		var wing := BoxMesh.new(); wing.size = Vector3(0.06, 0.38, 0.20)
		_add_part(wing, silver_mat, Vector3(-0.24, 1.84, -0.02), Vector3(-0.35, 0, 0.30))
		_add_part(wing, silver_mat, Vector3(0.24, 1.84, -0.02), Vector3(-0.35, 0, -0.30))
		var cape2 := BoxMesh.new(); cape2.size = Vector3(0.68, 1.12, 0.06)
		_add_part(cape2, navy_cloth, Vector3(0, 0.94, -0.30), Vector3(0.16, 0, 0))
		var blade := BoxMesh.new(); blade.size = Vector3(0.13, 1.54, 0.045)
		_add_part(blade, silver_mat, Vector3(-0.08, 1.26, -0.36), Vector3(0, 0, 0.34))
	elif role_id == "gale_feather":
		# 風羽行者（黑環渡鴉刺客風）：暗鋼鴉羽披肩＋青藍旋風三層羽翼＋雙短刃
		var crow_mat := _m_std(Color("151b26"), 0.55, 0.45)
		var gale_mat := _m_std(Color("0ea5e9"), 0.30, 0.30, Color("22d3ee"), 1.35)
		var gale_soft := _m_std(Color("67e8f9"), 0.40, 0.15, Color("22d3ee"), 0.95)
		for side_g in [-1.0, 1.0]:
			var f1 := BoxMesh.new(); f1.size = Vector3(0.56, 0.10, 0.16)
			_add_part(f1, gale_mat, Vector3(side_g * 0.44, 1.48, -0.24), Vector3(0.18, side_g * 0.35, side_g * 0.54))
			var f2 := BoxMesh.new(); f2.size = Vector3(0.46, 0.09, 0.14)
			_add_part(f2, gale_soft, Vector3(side_g * 0.52, 1.30, -0.26), Vector3(0.22, side_g * 0.32, side_g * 0.18))
			var f3 := BoxMesh.new(); f3.size = Vector3(0.36, 0.08, 0.12)
			_add_part(f3, crow_mat, Vector3(side_g * 0.40, 1.14, -0.28), Vector3(0.26, side_g * 0.28, -side_g * 0.22))
		var tail_f := BoxMesh.new(); tail_f.size = Vector3(0.24, 0.72, 0.05)
		_add_part(tail_f, crow_mat, Vector3(0.0, 0.84, -0.34), Vector3(0.38, 0, 0))
	elif role_id == "sage":
		# 賢者（黑環星象學者風）：深紫絲絨長袍披風＋浮空星月法典＋金環智輪
		var sage_gold := _m_std(Color("fbbf24"), 0.25, 0.82, Color("f59e0b"), 0.75)
		var sage_glow := _m_std(Color("8b5cf6"), 0.22, 0.25, Color("a78bfa"), 1.85)
		var cloak := _m_std(Color("2e1065"), 0.76, 0.12)
		var cape_s := BoxMesh.new(); cape_s.size = Vector3(0.62, 1.08, 0.06)
		_add_part(cape_s, cloak, Vector3(0, 0.94, -0.28), Vector3(0.14, 0, 0))
		var tome_cover := BoxMesh.new(); tome_cover.size = Vector3(0.36, 0.46, 0.08)
		_add_part(tome_cover, sage_glow, Vector3(0.44, 1.46, 0.16), Vector3(0.15, -0.35, -0.22))
		var halo := TorusMesh.new(); halo.inner_radius = 0.22; halo.outer_radius = 0.29; halo.rings = 20; halo.ring_segments = 6
		_add_part(halo, sage_gold, Vector3(0.0, 1.98, -0.10), Vector3(PI * 0.5, 0, 0))
	elif role_id == "ascetic":
		# 苦行僧（黑環苦行鐵佛風）：暗鐵袈裟披肩＋發光古銅大念珠環＋苦行錫杖
		var monk_cloth := _m_std(Color("3b2416"), 0.82, 0.08)
		var bronze_m := _m_std(Color("b45309"), 0.34, 0.76, Color("f59e0b"), 1.05)
		var cape_a := BoxMesh.new(); cape_a.size = Vector3(0.60, 1.02, 0.06)
		_add_part(cape_a, monk_cloth, Vector3(0, 0.94, -0.28), Vector3(0.14, 0, 0))
		var beads := TorusMesh.new(); beads.inner_radius = 0.28; beads.outer_radius = 0.36; beads.rings = 18; beads.ring_segments = 6
		_add_part(beads, bronze_m, Vector3(0, 1.48, 0.0), Vector3(0.55, 0, 0))
		var staff_a := CylinderMesh.new(); staff_a.top_radius = 0.04; staff_a.bottom_radius = 0.04; staff_a.height = 1.65; staff_a.radial_segments = 8
		_add_part(staff_a, bronze_m, Vector3(-0.22, 1.20, -0.32), Vector3(0, 0, 0.25))
		var ring_top := TorusMesh.new(); ring_top.inner_radius = 0.10; ring_top.outer_radius = 0.14; ring_top.rings = 14; ring_top.ring_segments = 6
		_add_part(ring_top, bronze_m, Vector3(-0.42, 2.02, -0.32))
	else:
		# 基礎破陣者：暗靛長披風＋微光夜燈
		var cape3 := BoxMesh.new(); cape3.size = Vector3(0.56, 1.00, 0.05)
		_add_part(cape3, navy_cloth, Vector3(0, 0.92, -0.26), Vector3(0.12, 0, 0))
		var lamp := BoxMesh.new(); lamp.size = Vector3(0.14, 0.18, 0.14)
		_add_part(lamp, _m_std(Color("f59e0b"), 0.2, 0.2, Color("fde047"), 1.6), Vector3(0.28, 0.85, -0.18))

func facing_to_yaw(theta: float) -> float:
	return PI * 0.5 - theta

func set_facing(theta: float) -> void:
	_target_yaw = facing_to_yaw(theta)

func play_stomp_anim() -> void:
	_stomp_dur = 0.42
	_stomp_t = _stomp_dur
	if ap != null and ap.has_animation("Jump_Full_Short"):
		var a := ap.get_animation("Jump_Full_Short")
		a.loop_mode = Animation.LOOP_NONE
		ap.play("Jump_Full_Short", 0.05, 1.9)
		_cur = "Jump_Full_Short"
		_oneshot = 0.36

func play_oneshot(n: String, speed: float = 1.0) -> void:
	# 無論是否有外部骨骼動畫，一律觸發實體前撲／三頭犬三首齊咬動畫！
	_atk_dur = 0.34 if char_role == "cerberus" else 0.30
	_atk_t = _atk_dur
	if ap == null or not ap.has_animation(n):
		return
	var a := ap.get_animation(n)
	a.loop_mode = Animation.LOOP_NONE
	ap.speed_scale = speed
	ap.play(n, 0.07, 1.0)
	_cur = n
	_oneshot = max(0.08, a.length / max(speed, 0.05) * 0.92)

func play_wave_release() -> void:
	if char_role == "wave_warden":
		_wave_release_t = 0.24

func _sample_wave_clip(at: float) -> void:
	if _cur != "Wave_Q":
		ap.speed_scale = 1.0
		ap.play("Wave_Q", 0.0, 1.0)
		ap.advance(0.0)
		_cur = "Wave_Q"
	ap.seek(at, true)
	ap.pause()

func _has(n: String) -> bool:
	return ap != null and ap.has_animation(n)

func _play(n: String, speed: float = 1.0, restart: bool = false) -> void:
	if not _has(n):
		return
	if _cur == n and not restart:
		ap.speed_scale = speed
		if not ap.is_playing():
			ap.play(n, 0.0, 1.0)
		return
	var a := ap.get_animation(n)
	var looping := n in ["Idle", "Running_A", "Running_B", "Walking_A", "Interact", "Spellcasting", "Spellcast_Long", "Spellcast_Raise", "Lie_Idle", "Blocking"]
	a.loop_mode = Animation.LOOP_LINEAR if looping else Animation.LOOP_NONE
	ap.speed_scale = speed
	ap.play(n, 0.15, 1.0)
	_cur = n

func set_label(suffix: String) -> void:
	var t := _label_base + suffix
	if t == _label_text:
		return
	_label_text = t
	if label != null:
		label.text = t

func set_label_visible(v: bool) -> void:
	if label != null and label.visible != v:
		label.visible = v

func update_actor(player: Dictionary, opts: Dictionary, delta: float) -> void:
	_t += delta
	var state: String = str(player.get("state", "healthy"))
	var gone := state == "escaped" or state == "recovered"
	if model != null:
		model.visible = not gone
	if ring != null:
		ring.visible = not gone
	if label != null:
		var show_lab: bool = not gone and not bool(opts.get("self", false))
		if show_lab:
			var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
			if cam != null:
				var cpos := cam.global_position
				var dx := cpos.x - global_position.x
				var dz := cpos.z - global_position.z
				show_lab = (dx * dx + dz * dz) > (2.6 * 2.6)
		if label.visible != show_lab:
			label.visible = show_lab
	if gone:
		return

	var channel: String = str(opts.get("channel", ""))
	_downed = state == "downed"

	if not _yaw_init:
		model.rotation.y = _target_yaw
		_yaw_init = true
	else:
		var yaw_rate: float = 34.0 if (channel == "vault_window" or channel == "vault_pallet") else 16.0
		model.rotation.y = lerp_angle(model.rotation.y, _target_yaw, clamp(delta * yaw_rate, 0.0, 1.0))

	var pos := Vector3(float(player["x"]), 0.0, float(player["y"]))
	var traveled := pos.distance_to(_last_pos) if _has_last else 0.0
	var is_hunter := char_role in ["wave_warden", "cerberus"]
	# 跳拍、傳送等大位移不拿來加速跑步循環。
	var moving := traveled > 0.004 and traveled <= maxf(0.6, delta * 8.0)
	if moving:
		var speed := traveled / maxf(delta, 0.001)
		var target_rate := clampf(speed / (1.67 if is_hunter else 1.54), 0.72, 1.9)
		_run_rate = lerpf(_run_rate, target_rate, 1.0 - exp(-12.0 * delta))
		if channel == "" and not _downed:
			_step_phase = fposmod(_step_phase + traveled / (0.52 if is_hunter else 0.45), 1.0)
	_last_pos = pos
	_has_last = true

	if ring_mat != null:
		if _downed:
			_bleed_pulse += delta * 5.0
			var a := 0.55 + 0.4 * sin(_bleed_pulse)
			ring_mat.albedo_color = Color(1.0, 0.32, 0.4, clamp(a, 0.0, 1.0))
		elif bool(opts.get("self", false)):
			var a2 := 0.78 + 0.16 * sin(_t * 3.0)
			ring_mat.albedo_color = Color(id_color.r, id_color.g, id_color.b, a2)
		else:
			ring_mat.albedo_color = Color(id_color.r, id_color.g, id_color.b, 0.68)
	var rs := 1.0 + 0.02 * sin(_t * 3.0)
	ring.scale = Vector3(rs, 1.0, rs)

	# 實體動態動畫：走路身體保持極度平穩（由骨骼腳部動畫驅動，絕不左右亂晃！）；一擊重劈踩板、三段式翻窗、明顯出刀與震暈！
	var v_frac: float = float(opts.get("vault_frac", -1.0))
	var b_frac: float = float(opts.get("break_frac", -1.0))
	var is_stunned: bool = bool(opts.get("stunned", false))
	var is_gale_dash: bool = bool(opts.get("gale_dash", false))
	var is_chaired: bool = bool(opts.get("chaired", false))
	var lunge_z := 0.0
	var pitch_x := 0.0
	var roll_z := 0.0
	var yaw_atk := 0.0
	var bob_y := 0.0
	var wave_release := _wave_release_t / 0.24
	_wave_release_t = maxf(0.0, _wave_release_t - delta)
	if _stomp_t > 0.0:
		_stomp_t = maxf(0.0, _stomp_t - delta)
		var su: float = 1.0 - clampf(_stomp_t / maxf(_stomp_dur, 0.01), 0.0, 1.0)
		if su < 0.48:
			# 沉穩高抬腳蓄勢（0~48%）
			var su1: float = smoothstep(0.0, 0.48, su)
			bob_y = su1 * 0.72
			pitch_x = -su1 * 0.24
		elif su < 0.68:
			# 轟然重踏砸地（48~68%）
			var su2: float = smoothstep(0.48, 0.68, su)
			bob_y = lerpf(0.72, -0.14, su2)
			pitch_x = lerpf(-0.24, 0.32, su2)
		else:
			# 回彈穩住（68~100%）
			var su3: float = smoothstep(0.68, 1.0, su)
			bob_y = lerpf(-0.14, 0.0, su3)
			pitch_x = lerpf(0.32, 0.0, su3)
	elif is_chaired:
		bob_y = sin(_t * 3.0) * 0.03
	elif is_stunned:
		pitch_x = -0.32
		roll_z = sin(_t * 15.0) * 0.14
		lunge_z = -0.18
	elif channel == "break_pallet" and b_frac >= 0.0:
		# 一擊壓迫感踩板／重劈：0~66% 沉穩舉臂蓄力 → 66~82% 爆發性一擊猛砸 → 82~100% 霸氣收勢！
		if b_frac < 0.66:
			var w: float = smoothstep(0.0, 0.66, b_frac)
			bob_y = w * 0.28
			pitch_x = -w * 0.26
			lunge_z = -w * 0.16
			if char_role == "wave_warden":
				yaw_atk = -w * 0.42
		elif b_frac < 0.84:
			var sm: float = smoothstep(0.66, 0.84, b_frac)
			bob_y = lerpf(0.28, 0.0, sm)
			pitch_x = lerpf(-0.26, 0.52, sm)
			lunge_z = lerpf(-0.16, 0.46, sm)
			if char_role == "wave_warden":
				yaw_atk = lerpf(-0.42, 0.55, sm)
		else:
			var rec_b: float = smoothstep(0.84, 1.0, b_frac)
			pitch_x = lerpf(0.52, 0.0, rec_b)
			lunge_z = lerpf(0.46, 0.0, rec_b)
			if char_role == "wave_warden":
				yaw_atk = lerpf(0.55, 0.0, rec_b)
	elif char_role == "wave_warden" and channel == "cast_wave":
		var charge := smoothstep(0.0, 1.0, float(opts.get("wave_charge", 0.0)))
		pitch_x = -0.22 * charge
		yaw_atk = -0.33 * charge
		lunge_z = -0.22 * charge
		bob_y = -0.10 * charge
	elif wave_release > 0.0:
		var push := wave_release * wave_release
		pitch_x = 0.38 * push
		lunge_z = 0.58 * push
		yaw_atk = 0.16 * push
	elif _atk_t > 0.0:
		_atk_t = maxf(0.0, _atk_t - delta)
		var u: float = 1.0 - clampf(_atk_t / maxf(_atk_dur, 0.01), 0.0, 1.0)
		var ak: float = sin(u * PI)
		lunge_z = ak * (0.56 if char_role == "cerberus" else 0.52)
		pitch_x = ak * 0.30
		if char_role == "wave_warden":
			yaw_atk = lerpf(-0.55, 0.72, clampf(u * 1.45, 0.0, 1.0)) * (1.0 - maxf(0.0, (u - 0.7) / 0.3))
	elif channel == "cerberus_lunge" or is_gale_dash:
		lunge_z = 0.28
		pitch_x = 0.26
	elif v_frac >= 0.0:
		# 三段式自然跨窗／翻板：起跳撐窗(0~0.22) → 壓身側跨(0.22~0.78) → 落地微蹲緩衝(0.78~1.0)
		var is_hunter_v: bool = (char_role == "wave_warden" or char_role == "cerberus")
		if v_frac < 0.22:
			var k1: float = smoothstep(0.0, 0.22, v_frac)
			pitch_x = k1 * 0.26
			bob_y = -k1 * 0.06
		elif v_frac < 0.78:
			var k2: float = (v_frac - 0.22) / 0.56
			pitch_x = lerpf(0.26, 0.42, sin(k2 * PI))
			roll_z = 0.0 if is_hunter_v else sin(k2 * PI) * 0.28
		else:
			var k3: float = (v_frac - 0.78) / 0.22
			pitch_x = lerpf(0.26, 0.0, k3)
			bob_y = -sin(k3 * PI) * 0.11
	elif moving and not _downed:
		# 踏地頓挫感（零左右亂晃 roll_z=0！每步踩地有乾脆的落腳下壓＋推進節奏，徹底告別像滑冰平移！）
		var step_ph: float = _step_phase
		# 前 28% 踩地壓實微沉 → 中段俐落抬步推進 → 尾段乾脆落腳！
		if step_ph < 0.25:
			var pk: float = sin((step_ph / 0.25) * PI)
			bob_y = -pk * 0.045
			lunge_z = -pk * 0.025
		else:
			var lk_s: float = sin(((step_ph - 0.25) / 0.75) * PI)
			bob_y = pow(lk_s, 0.65) * (0.075 if ap == null else 0.032)
			lunge_z = lk_s * (0.045 if ap == null else 0.020)
		pitch_x = 0.06 if ap == null else 0.03
	model.position = Vector3(0.0, bob_y, 0.0) + Vector3(sin(model.rotation.y), 0.0, cos(model.rotation.y)) * lunge_z
	model.rotation.x = pitch_x
	model.rotation.z = roll_z
	if absf(yaw_atk) > 0.001:
		model.rotation.y = _target_yaw + yaw_atk

	# 三頭犬專屬三首動畫：普攻「三顆頭同時前撲撕咬」、零階滑模飛掠「中央主首單獨前伸撲咬」！
	if char_role == "cerberus" and _cerb_heads.size() == 3:
		var atk_k: float = sin(clampf(_atk_t / maxf(_atk_dur, 0.01), 0.0, 1.0) * PI) if _atk_t > 0.0 else 0.0
		var is_lunge: bool = (channel == "cerberus_lunge")
		for hi in range(3):
			var hn: Node3D = _cerb_heads[hi]
			var rp: Vector3 = _cerb_rest[hi]
			var off := Vector3.ZERO
			if atk_k > 0.01:
				# 普攻：三顆頭同時往前猛撲撕咬！（Blender -Y -> Godot +Z）
				off = Vector3(0.0, -atk_k * 0.10, atk_k * 0.78)
				hn.rotation.x = atk_k * 0.30
			elif is_lunge:
				# 零階／二階衝刺：中央主首大幅前伸咬擊，左右兩首收攏跟隨！
				if hi == 0:
					off = Vector3(0.0, -0.06, 1.08)
					hn.rotation.x = 0.24
				else:
					off = Vector3(0.0, 0.04, -0.18)
					hn.rotation.x = -0.12
			else:
				var hb := sin(_t * (9.0 if moving else 3.2) + float(hi) * 1.4)
				off = Vector3(0.0, hb * 0.04, (0.10 if moving else 0.0) + hb * 0.03)
				hn.rotation.x = 0.0
			hn.position = rp + off

	if _has("Wave_Q") and not is_stunned and not is_chaired and not _downed:
		if channel == "cast_wave":
			# 停在最後一個蓄力關鍵幀；只有裁判發射事件才能切到第 12 幀。
			_sample_wave_clip(clampf(float(opts.get("wave_charge", 0.0)), 0.0, 1.0) * (11.0 / 60.0))
			return
		if wave_release > 0.0:
			_sample_wave_clip(minf(0.433, 0.20 + (1.0 - wave_release) * 0.24))
			return

	if _oneshot > 0.0:
		_oneshot -= delta
		if _oneshot <= 0.0:
			_cur = ""
		return

	if is_chaired:
		_play("Idle", 0.65)
		return

	if _downed:
		_play("Lie_Idle", 0.55)
		return

	if channel != "":
		_act_phase += delta
		match channel:
			"vault_window", "vault_pallet":
				_play("Running_A", 1.55)
			"pickup_downed":
				# 彎腰攝縛動作：前傾下壓＋伸手撈起
				_play("Interact", 1.65)
				if model != null:
					var p_k := sin(clampf(_act_phase / 1.40, 0.0, 1.0) * PI)
					model.position.y = lerpf(model.position.y, -0.32 * p_k, minf(1.0, delta * 14.0))
					model.rotation.x = lerpf(model.rotation.x, 0.42 * p_k, minf(1.0, delta * 14.0))
			"chair_survivor":
				# 推入封印尖刺動作：高舉蓄勢→前壓扣鎖
				_play("Spellcast_Raise", 1.55)
				if model != null:
					var c_k := clampf(_act_phase / 1.20, 0.0, 1.0)
					model.position.y = lerpf(model.position.y, 0.14 * sin(c_k * PI), minf(1.0, delta * 14.0))
					model.rotation.x = lerpf(model.rotation.x, lerpf(-0.18, 0.36, c_k), minf(1.0, delta * 14.0))
			"upload", "cast_zone_wave", "plant_staff":
				_play("Spellcasting", 1.3)
			"tp_channel", "cast_wave", "cast_burst", "cerberus_lunge":
				_play("Spellcast_Raise", 1.45)
			"extract":
				_play("Interact", 1.4)
			"selfrevive":
				_play("Lie_Idle", 0.8)
			_:
				_play("Interact", 1.35)
		return
	else:
		_act_phase = 0.0
		if model != null and not is_stunned:
			model.rotation.x = lerpf(model.rotation.x, 0.0, minf(1.0, delta * 12.0))

	if moving:
		_play("Running_A", _run_rate)
	elif _has("Idle"):
		_play("Idle", 1.0)
	elif _has("Wave_Q"):
		_sample_wave_clip(0.0)

func reset_motion() -> void:
	_has_last = false
	_wave_release_t = 0.0
	_step_phase = 0.0
	_run_rate = 1.0
