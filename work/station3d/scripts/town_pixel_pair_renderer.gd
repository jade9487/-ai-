extends Node
## 裁判端渲染器；回傳值只有以席位分開的 RGB24 影格。

const Pair := preload("res://scripts/town_pixel_pair.gd")
const Rig := preload("res://scripts/camera_rig.gd")
const SIZE := Vector2i(320, 180)

var _views: Dictionary = {}
var _capturing := false

func _ensure_view(seat: String) -> void:
	if _views.has(seat):
		return
	var viewport := SubViewport.new()
	viewport.name = "SeatView_" + seat
	viewport.size = SIZE
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(viewport)
	var world := World.new()
	viewport.add_child(world)
	var camera := Rig.new()
	viewport.add_child(camera)
	_views[seat] = {"viewport": viewport, "world": world, "camera": camera, "last_time": 0.0}

func capture(pair: Pair, elapsed_sim: float = 0.0) -> Dictionary:
	if _capturing or DisplayServer.get_name() == "headless":
		return {}
	var seats := pair.response_seats()
	if seats.is_empty():
		return {}
	_capturing = true
	var snapshot: Dictionary = pair.state.duplicate(true)
	var angles: Dictionary = pair.yaw.duplicate()
	for seat: String in seats:
		_ensure_view(seat)
		var view: Dictionary = _views[seat]
		var viewport: SubViewport = view["viewport"]
		var world: World = view["world"]
		var rig: Rig = view["camera"]
		var state := snapshot.duplicate(true)
		var actor := StationRules.get_player(state, seat)
		if actor.is_empty():
			_capturing = false
			return {}
		var side := "regulator" if seat == "R" else "survivor"
		var obs := StationRules.observe_for_regulator(state) if seat == "R" else StationRules.observe_for_survivor(state, seat)
		rig.set_match_map(state["match_map"])
		rig.set_look(float(angles[seat]), 0.34)
		var sim_time := float(snapshot.get("time", 0.0))
		var since_last := sim_time - float(view["last_time"])
		world.sync(state, side, maxf(0.0, since_last) if elapsed_sim > 0.0 else 0.0, rig.yaw, seat, obs)
		view["last_time"] = sim_time
		rig.snap_to(world.tw(float(actor["x"]), float(actor["y"])))
		viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var frames := {}
	for seat: String in seats:
		var viewport: SubViewport = _views[seat]["viewport"]
		var image := viewport.get_texture().get_image()
		if image == null or image.is_empty() or image.get_size() != SIZE:
			_capturing = false
			return {}
		image.convert(Image.FORMAT_RGB8)
		var frame := image.get_data()
		if frame.size() != SIZE.x * SIZE.y * 3:
			_capturing = false
			return {}
		frames[seat] = frame
	_capturing = false
	return frames
