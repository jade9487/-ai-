class_name CameraRig
extends Node3D
## 第三人稱越肩攝影機。
## - 滑鼠控制 yaw（水平環繞）與 pitch（俯仰）。
## - 以格線解析（規則引擎同一張地圖）做牆體避讓，鏡頭不會穿進牆裡。
## - 選單模式時改為慢速環繞整座氣象站的 flyover。

const TILE := 3.6
const CAM_DIST := 6.00
const SHOULDER := 0.52
const FOCUS_H := 2.08

var camera: Camera3D
var yaw := 0.0
var pitch := 0.30
var dist := CAM_DIST
var _focus := Vector3.ZERO
var _follow_target := Vector3.ZERO
var _has_focus := false
var _cur_dist := CAM_DIST
var _shake := 0.0
var _fov_punch := 0.0
var _lift := 0.0
var _fly_t := 0.0
var _fly_blend := 0.0

## 鏡頭被牆擋住時自動「往上抬」的仰角（只改變鏡頭位置，不改變玩家視線/瞄準）。
## 效果：背靠牆時鏡頭會升到牆上方俯看，而不是整台貼到角色背上。
func _eff_pitch() -> float:
	return clampf(pitch + _lift, -0.30, 1.18)

func _ready() -> void:
	camera = Camera3D.new()
	camera.name = "PlayCamera"
	camera.fov = 62.0
	camera.near = 0.06
	camera.far = 260.0
	add_child(camera)
	camera.current = true

func set_look(yaw_in: float, pitch_in: float = 0.30) -> void:
	yaw = wrapf(yaw_in, -PI, PI)
	pitch = clamp(pitch_in, -0.30, 0.95)

func add_look(rel: Vector2, sens: float = 0.0025) -> void:
	yaw = wrapf(yaw - rel.x * sens, -PI, PI)
	pitch = clamp(pitch + rel.y * sens, -0.30, 0.95)

## 攝影機水平朝向（規則座標系 x→右、y→下，對應世界 x、z）。
func forward_xz() -> Vector2:
	return Vector2(-sin(yaw), -cos(yaw))

func right_xz() -> Vector2:
	return Vector2(cos(yaw), -sin(yaw))

func add_shake(amount: float) -> void:
	_shake = max(_shake, amount)

func add_punch(amount: float) -> void:
	_fov_punch = maxf(_fov_punch, clampf(amount, 0.0, 7.5))

func snap_to(target: Vector3) -> void:
	_follow_target = target
	_focus = target
	_has_focus = true
	_lift = _want_lift()
	_cur_dist = _compute_dist(_focus, _eff_pitch())
	_apply_follow(0.0)

## 每幀跟隨目標（世界座標，通常是被操控角色的腳底位置）。
func follow(target: Vector3, delta: float) -> void:
	_follow_target = target
	var spd_xy: float = Vector2(target.x - _focus.x, target.z - _focus.z).length() / maxf(delta, 0.001) if _has_focus else 0.0
	var want_fov: float = (65.5 if spd_xy > 1.8 else 62.0) - _fov_punch
	_fov_punch = maxf(0.0, _fov_punch - delta * 28.0)
	if camera != null and absf(camera.fov - want_fov) > 0.05:
		camera.fov = lerpf(camera.fov, want_fov, 1.0 - exp(-12.0 * delta))
	if not _has_focus:
		_focus = target
		_has_focus = true
	else:
		# 幀率無關指數平滑，跟隨緊緻無拖尾且不抖動
		var k: float = 1.0 - exp(-22.0 * delta)
		_focus.x = lerpf(_focus.x, target.x, k)
		_focus.z = lerpf(_focus.z, target.z, k)
		_focus.y = lerpf(_focus.y, target.y, 1.0 - exp(-18.0 * delta))
	_apply_follow(delta)
	_shake = max(0.0, _shake - delta * 26.0)

func _apply_follow(delta: float) -> void:
	if camera == null:
		return
	var pivot := _focus + Vector3(0.0, FOCUS_H, 0.0)
	var right := Vector3(cos(yaw), 0.0, -sin(yaw))
	var fwd := Vector3(-sin(yaw), 0.0, -cos(yaw))
	var pivot_s := pivot + right * SHOULDER
	var wl := _want_lift()
	if delta > 0.0:
		var lk: float = 1.0 - exp(-(6.5 if wl > _lift else 3.8) * delta)
		_lift = lerpf(_lift, wl, lk)
	else:
		_lift = wl
	var ep := _eff_pitch()
	var want := _compute_dist(_focus, ep)
	if delta > 0.0:
		# 柔和進出防抽搐（告別 0.5 暴力瞬拉！）
		var dk: float = 1.0 - exp(-(10.5 if want < _cur_dist else 5.2) * delta)
		_cur_dist = lerpf(_cur_dist, want, dk)
	else:
		_cur_dist = want
	var cp := cos(ep)
	var sp := sin(ep)
	var cam_pos := pivot_s - fwd * (_cur_dist * cp) + Vector3(0.0, 1.0, 0.0) * (_cur_dist * sp + 0.25)
	cam_pos.y = max(cam_pos.y, _focus.y + 0.42)
	if _shake > 0.001:
		var t := Time.get_ticks_msec() * 0.001
		cam_pos += Vector3(sin(t * 71.0), cos(t * 57.0), sin(t * 63.0)) * (_shake * 0.012)
	if not _match_map.is_empty():
		# 使用當拍角色位置，避免平滑焦點在轉角時切進牆內。
		var origin := _follow_target + Vector3.UP * FOCUS_H
		cam_pos = _clip_follow_path(origin, cam_pos)
	camera.position = cam_pos
	var look_target := pivot + fwd * 1.6 + Vector3(0.0, 0.12, 0.0)
	if cam_pos.distance_to(look_target) > 0.05:
		camera.look_at(look_target, Vector3.UP)

## 檢查含肩位、平滑與震動的最終路徑；碰牆時立即縮短。
func _clip_follow_path(origin: Vector3, desired: Vector3) -> Vector3:
	var steps := maxi(1, ceili(origin.distance_to(desired) / 0.10))
	var safe := 0.0
	for i in range(1, steps + 1):
		var t := float(i) / float(steps)
		if _blocked(origin.lerp(desired, t)):
			var blocked := t
			for unused in range(5):
				var mid := (safe + blocked) * 0.5
				if _blocked(origin.lerp(desired, mid)):
					blocked = mid
				else:
					safe = mid
			return origin.lerp(desired, safe)
		safe = t
	return desired

## 找出最小的上抬角度，讓鏡頭不被牆擋住（最多抬 0.96 弧度；抬不到就取能拉到最遠的角度）。
func _want_lift() -> float:
	var base_p := clampf(pitch, -0.30, 1.18)
	var base_d := _compute_dist(_focus, base_p)
	if base_d >= dist - 1.2:
		return 0.0
	var best_d := base_d
	var best_l := 0.0
	for i in range(1, 9):
		var l := 0.12 * float(i)
		if pitch + l > 1.18:
			break
		var d2 := _compute_dist(_focus, pitch + l)
		if d2 > best_d + 0.05:
			best_d = d2
			best_l = l
		if d2 >= dist - 1.2:
			break
	return best_l

## 從角色到攝影機連線取樣，找最遠不被牆擋住的距離比例。pitch_in 為此候選鏡頭用的仰角。
func _compute_dist(focus: Vector3, pitch_in: float = -99.0) -> float:
	var p_use := pitch if pitch_in < -90.0 else pitch_in
	var pivot := focus + Vector3(0.0, FOCUS_H, 0.0)
	var right := Vector3(cos(yaw), 0.0, -sin(yaw))
	var fwd := Vector3(-sin(yaw), 0.0, -cos(yaw))
	var start := pivot + right * SHOULDER
	var cp := cos(p_use)
	var sp := sin(p_use)
	var full := start - fwd * (dist * cp) + Vector3(0.0, 1.0, 0.0) * (dist * sp + 0.25)
	# 先檢查起點是否已在牆裡（角色貼牆時）：往內側退一點
	var steps := 26
	var ok_t := 0.12
	for i in range(1, steps + 1):
		var t := float(i) / float(steps)
		var p := start.lerp(full, t)
		p.y = max(p.y, 0.42)
		if _blocked(p):
			break
		ok_t = t
	return max(1.25, dist * ok_t - 0.15)

var _match_map: Dictionary = {}

func set_match_map(map: Dictionary) -> void:
	_match_map = map

func _map_center() -> Vector3:
	return Vector3(float(_match_map.get("width", StationRules.W)) * TILE * 0.5, 0.0, float(_match_map.get("height", StationRules.H)) * TILE * 0.5)

func _blocked(p: Vector3) -> bool:
	# 與薄牆 3D 實體 1:1 對齊（不再把整格 3m×3m 當方塊誤觸鏡頭急拉！）
	for off in [Vector2.ZERO, Vector2(0.18, 0.0), Vector2(-0.18, 0.0), Vector2(0.0, 0.18), Vector2(0.0, -0.18)]:
		var gx: float = (p.x + off.x) / TILE
		var gz: float = (p.z + off.y) / TILE
		if not _match_map.is_empty():
			var height := wall_height_at(gx * TILE, gz * TILE)
			if height > 0.0 and height > p.y - 0.15:
				return true
			continue
		if StationRules.point_wall_tier(gx, gz) >= StationRules.WALL_HIGH:
			var h: float = wall_height_for(int(floor(gx)), int(floor(gz)))
			if h > p.y - 0.15:
				return true
	return false

## 與 world.gd 的高牆高度一致（外框 6.8m、內牆 5.4m）。
static func wall_height_for(tx: int, ty: int) -> float:
	if tx == 0 or ty == 0 or tx == StationRules.W - 1 or ty == StationRules.H - 1:
		return 6.8
	return 5.4

func wall_height_at(wx: float, wz: float) -> float:
	var tx := int(floor(wx / TILE))
	var ty := int(floor(wz / TILE))
	if not _match_map.is_empty():
		if tx < 0 or ty < 0 or tx >= int(_match_map["width"]) or ty >= int(_match_map["height"]):
			return 3.8
		var heights: Dictionary = _match_map["camera_cover_heights"]
		return float(heights.get(Vector2i(tx, ty), 0.0))
	if not StationRules.in_bounds(tx, ty):
		return 0.0
	if StationRules.tile_at(tx, ty) != "#":
		return 0.0
	return wall_height_for(tx, ty)

## 選單用：緩慢環繞整張地圖的展示鏡頭。
func flyover(delta: float, instant: bool = false) -> void:
	if camera == null:
		return
	_fly_t += delta
	var center := _map_center()
	var ang := 0.9 + _fly_t * 0.085
	var rad := 34.0 + sin(_fly_t * 0.11) * 3.0
	var h := 22.0 + sin(_fly_t * 0.17) * 2.5
	var pos := center + Vector3(cos(ang) * rad, h, sin(ang) * rad * 0.74)
	var look := center + Vector3(sin(_fly_t * 0.07) * 3.2, 0.8, cos(_fly_t * 0.09) * 1.6)
	if instant or _fly_blend <= 0.0:
		camera.position = pos
	else:
		camera.position = camera.position.lerp(pos, clamp(delta * 3.0, 0.0, 1.0))
	_fly_blend = 1.0
	camera.look_at(look, Vector3.UP)
	if camera.fov != 58.0:
		camera.fov = lerp(camera.fov, 58.0, clamp(delta * 4.0, 0.0, 1.0)) if not instant else 58.0

## 廣角俯視選點鏡頭（波紋司按 R 選擇要封烈波的封印石／傳送陣時使用，整張 56×42 一次收進畫面可直接滑鼠點擊！）。
func follow_wide_overview(target_world: Vector3, delta: float) -> void:
	if camera == null:
		return
	var map_center := _map_center()
	var focus_pt := map_center.lerp(target_world, 0.14)
	var desired_pos := focus_pt + Vector3(0.0, 62.0, 26.0)
	var k := clampf(delta * 10.0, 0.0, 1.0)
	camera.position = camera.position.lerp(desired_pos, k)
	camera.fov = lerpf(camera.fov, 74.0, k)
	camera.look_at(focus_pt, Vector3.UP)

## 將滑鼠螢幕座標投影到 y=0 地面，回傳規則網格座標 (x, y)（無效回傳 Vector2(-1, -1)）。
func screen_to_ground_xz(screen_pos: Vector2) -> Vector2:
	if camera == null:
		return Vector2(-1.0, -1.0)
	var orig := camera.project_ray_origin(screen_pos)
	var dir := camera.project_ray_normal(screen_pos)
	if absf(dir.y) < 1e-4:
		return Vector2(-1.0, -1.0)
	var t := -orig.y / dir.y
	if t <= 0.0:
		return Vector2(-1.0, -1.0)
	var hit := orig + dir * t
	return Vector2(hit.x / TILE, hit.z / TILE)

## 3D 回放導播鏡頭（overview=高空戰術導播鳥瞰；玩家視角使用真實第三人稱越肩視角跟隨其朝向，按住滑鼠右鍵可自由旋轉！）
func follow_director(target_world: Vector3, overview: bool, delta: float) -> void:
	if camera == null:
		return
	var map_center := _map_center()
	var focus_pt: Vector3 = map_center.lerp(target_world, 0.32) if overview else target_world
	var desired_pos: Vector3 = (focus_pt + Vector3(0.0, 48.0, 26.0)) if overview else (focus_pt + Vector3(0.0, 15.5, 13.0))
	var k := clampf(delta * 7.0, 0.0, 1.0)
	camera.position = camera.position.lerp(desired_pos, k)
	camera.fov = lerpf(camera.fov, 68.0 if overview else 62.0, k)
	camera.look_at(focus_pt + Vector3(0.0, 0.8, 0.0), Vector3.UP)

## 回放「穩定觀戰追尾視角」：低通濾波＋最大轉速限制＋略高俯角，徹底消除 Bot 急轉造成的暈眩晃動！（按住右鍵仍可自由旋轉）
func follow_replay_pov(target_world: Vector3, facing_rad: float, delta: float, manual_orbit: bool = false) -> void:
	if camera == null:
		return
	if not manual_orbit:
		var want_yaw := wrapf(-facing_rad - PI * 0.5, -PI, PI)
		var dy := wrapf(want_yaw - yaw, -PI, PI)
		if absf(dy) > 0.22:
			var step_y := clampf(dy * clampf(delta * 1.6, 0.0, 1.0), -1.15 * delta, 1.15 * delta)
			yaw = wrapf(yaw + step_y, -PI, PI)
		pitch = lerpf(pitch, 0.42, clampf(delta * 2.5, 0.0, 1.0))
	follow(target_world, delta)

func end_flyover() -> void:
	_fly_blend = 0.0
	_has_focus = false
	if camera != null:
		camera.fov = 73.0
