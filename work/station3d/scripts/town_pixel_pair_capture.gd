extends SceneTree
## 本機裁判／啟動器橋接，不是 worker 介面。

const Pair := preload("res://scripts/town_pixel_pair.gd")
const Renderer := preload("res://scripts/town_pixel_pair_renderer.gd")
const ACTION_DEADLINE_MS := 8000
const MAX_ACTION_BYTES := 256
const MAX_ROUNDS := 6010 # 600 秒約需 6000 輪，另留浮點累加餘裕。

func _initialize() -> void:
	_run.call_deferred()

func _fail(message: String) -> void:
	push_error("TOWN_PAIR_CAPTURE: " + message)
	quit(1)

func _publish(path: String, payload: PackedByteArray) -> bool:
	var staging := path + ".tmp"
	var file := FileAccess.open(staging, FileAccess.WRITE)
	if file == null:
		return false
	file.store_buffer(payload)
	file.flush()
	var error := file.get_error()
	file.close()
	return error == OK and DirAccess.rename_absolute(staging, path) == OK

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 3 or not args[1].is_valid_int() or not args[2].is_valid_int():
		_fail("用法：-- <本機橋接目錄> <種子> <輪數> [--five-seats] [--smoke-seconds=秒數]")
		return
	var five_seats := false
	var smoke_seconds := 0.0
	for option in args.slice(3):
		if option == "--five-seats" and not five_seats:
			five_seats = true
		elif option.begins_with("--smoke-seconds=") and smoke_seconds == 0.0:
			var value := option.get_slice("=", 1)
			if option.count("=") != 1 or not value.is_valid_float():
				_fail("測試時限必須是數字")
				return
			smoke_seconds = float(value)
			if not (smoke_seconds >= 0.05 and smoke_seconds <= 30.0):
				_fail("測試時限須介於 0.05–30 秒")
				return
		else:
			_fail("重複或不明的參數：" + option)
			return
	var directory := args[0]
	var turns := int(args[2])
	if not directory.is_absolute_path() or not DirAccess.dir_exists_absolute(directory) or turns < 1 or turns > MAX_ROUNDS:
		_fail("目錄必須存在，且輪數須介於 1–6010")
		return
	if DisplayServer.get_name() == "headless":
		_fail("小鎮 RGB 需要圖形模式")
		return
	var pair := Pair.new(int(args[1]), five_seats, smoke_seconds)
	if pair.state.get("map_id") != "town_v02" or pair.state.get("phase") != "playing":
		_fail("無法建立小鎮 v02 對局")
		return
	var renderer := Renderer.new()
	root.add_child(renderer)
	var elapsed_sim := 0.0
	var completed := 0
	for turn in range(turns):
		if pair.state["phase"] != "playing":
			break
		var base := directory.path_join("turn-%04d" % turn)
		var tick := int(pair.state["tick"])
		var seats := pair.response_seats()
		var frames: Dictionary = await renderer.capture(pair, elapsed_sim)
		if frames.keys() != seats or int(pair.state["tick"]) != tick:
			_fail("擷取失敗或裁判 tick 改變：%d" % turn)
			return
		for seat: String in seats:
			if not _publish(base + "-" + seat + ".rgb", frames[seat]):
				_fail("無法發布影格：%d %s" % [turn, seat])
				return
		var ready := {"turn": turn, "tick": tick}
		if five_seats:
			ready["seats"] = seats
		if not _publish(base + ".ready", JSON.stringify(ready).to_utf8_buffer()):
			_fail("無法發布就緒標記：%d" % turn)
			return
		var deadline := Time.get_ticks_msec() + ACTION_DEADLINE_MS
		var action: FileAccess = null
		while Time.get_ticks_msec() < deadline:
			if FileAccess.file_exists(directory.path_join("cancel")):
				print("TOWN_PAIR_CANCEL ", JSON.stringify({"turn": turn, "tick": tick}))
				quit(2)
				return
			action = FileAccess.open(base + ".actions", FileAccess.READ)
			if action != null:
				break
			await process_frame
		if action == null:
			_fail("等待本輪操作逾時：輪次 %d，tick %d 未結算" % [turn, tick])
			return
		var size := action.get_length()
		if size < 1 or size > MAX_ACTION_BYTES:
			action.close()
			_fail("批次大小不符：輪次 %d，tick %d 未結算" % [turn, tick])
			return
		var batch: Variant = JSON.parse_string(action.get_as_text())
		action.close()
		if not batch is Dictionary or batch.size() != 3 or batch.get("turn") != turn or batch.get("tick") != tick or not batch.get("keys") is Dictionary:
			_fail("批次格式、輪次或 tick 不符：輪次 %d，tick %d 未結算" % [turn, tick])
			return
		var result := pair.apply_batch(batch["keys"])
		if not result["accepted"]:
			_fail("批次缺少本輪完整合法操作：輪次 %d，tick %d 未結算" % [turn, tick])
			return
		elapsed_sim = float(result["ticks"]) * Pair.STEP
		completed += 1
		print("TOWN_PAIR_COMMIT ", JSON.stringify({"turn": turn, "before": tick, "after": result["tick"], "ticks": result["ticks"]}))
	var done := {"rounds": completed, "tick": pair.state["tick"], "phase": pair.state["phase"]}
	if pair.state["phase"] == "over":
		done["result"] = pair.state["result"]
		done["reason"] = pair.state["reason"]
	print("TOWN_PAIR_DONE ", JSON.stringify(done))
	quit(0)
