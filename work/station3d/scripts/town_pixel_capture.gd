extends SceneTree
## 受信任的本機擷取端；交換目錄只供裁判與啟動器使用，不交給參賽 worker。

const FRAME_WIDTH := 320
const FRAME_HEIGHT := 180
const TICKS_PER_ACTION := 6
const STEP := 1.0 / 60.0
const RESPONSE_TIMEOUT_MS := 5000

func _initialize() -> void:
	run.call_deferred()

func fail(message: String) -> void:
	push_error("TOWN_PIXEL_CAPTURE: " + message)
	quit(1)

func run() -> void:
	var trace_motion := "--pixel-trace-motion" in OS.get_cmdline_user_args()
	var directory := ""
	var turns := 0
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--pixel-dir="):
			directory = arg.trim_prefix("--pixel-dir=")
		elif arg.begins_with("--pixel-turns="):
			turns = int(arg.trim_prefix("--pixel-turns="))
	if not directory.is_absolute_path() or not DirAccess.dir_exists_absolute(directory) or turns < 1 or turns > 600:
		fail("需要本機交換目錄與 1–600 輪")
		return
	var path := str(ProjectSettings.get_setting("application/run/main_scene"))
	if change_scene_to_file(path) != OK:
		fail("無法載入正式主場景")
		return
	await scene_changed
	var game: Node = current_scene
	game.set_process(false)
	game.set_process_input(false)
	game.set_process_unhandled_input(false)
	if not bool(game._pixel_seat_enabled()):
		fail("需要 --play=survivor 或 --play=regulator，並指定 --map=town_v02 --pixel-seat")
		return
	var hud: Control = game.get("hud")
	hud.hide()
	var state: Dictionary = game.get("_state")
	var actor_id := "R" if str(game.get("_side")) == "regulator" else "S1"
	game.set("_acc", 0.0)
	game._process(0.0)
	for turn in range(turns):
		if str(state.get("phase", "")) != "playing":
			break
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		if image == null or image.is_empty():
			fail("無法讀取視窗畫面；請使用圖形模式")
			return
		image.resize(FRAME_WIDTH, FRAME_HEIGHT, Image.INTERPOLATE_BILINEAR)
		image.convert(Image.FORMAT_RGB8)
		var dest := directory.path_join("frame_%06d.rgb" % turn)
		var staging := dest + ".tmp"
		var file := FileAccess.open(staging, FileAccess.WRITE)
		if file == null:
			fail("無法寫入 RGB 畫面")
			return
		file.store_buffer(image.get_data())
		var write_error := file.get_error()
		file.close()
		if write_error != OK or DirAccess.rename_absolute(staging, dest) != OK:
			fail("無法發布 RGB 畫面")
			return
		var action_path := directory.path_join("key_%06d.bin" % turn)
		var deadline := Time.get_ticks_msec() + RESPONSE_TIMEOUT_MS
		var key := "."
		var received := false
		while Time.get_ticks_msec() < deadline:
			var input := FileAccess.open(action_path, FileAccess.READ)
			if input != null:
				var payload := input.get_buffer(2)
				input.close()
				if payload.size() == 1 and payload[0] in [46, 119, 97, 115, 100, 101, 113, 114, 102]:
					key = String.chr(payload[0])
				received = true
				break
			await process_frame
		if not received:
			fail("無法在期限內讀取啟動器回覆，輪次 %d" % turn)
			return
		game.set_pixel_seat_key(key)
		var before := int(state["tick"])
		var origin := actor_position(state, actor_id) if trace_motion else Vector2.ZERO
		for unused in range(TICKS_PER_ACTION):
			if str(state.get("phase", "")) != "playing":
				break
			game._process(STEP)
		game.set_pixel_seat_key(".")
		if str(state.get("phase", "")) == "playing" and int(state["tick"]) != before + TICKS_PER_ACTION:
			fail("裁判步數與固定步長不符")
			return
		hud.hide()
		print("TOWN_PIXEL_TURN ", turn, " ticks=", int(state["tick"]) - before)
		if trace_motion:
			var movement := actor_position(state, actor_id).distance_to(origin)
			print("TOWN_PIXEL_MOTION ", JSON.stringify({"turn": turn, "key": key, "distance_tiles": movement}))
	print("TOWN_PIXEL_CAPTURE_DONE")
	quit(0)

func actor_position(state: Dictionary, actor_id: String) -> Vector2:
	var actor := StationRules.get_player(state, actor_id)
	return Vector2(float(actor["x"]), float(actor["y"]))
