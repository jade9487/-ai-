extends SceneTree
## godot --headless --path work/station3d -s res://scripts/test_town_pixel_pair.gd

const Pair := preload("res://scripts/town_pixel_pair.gd")
var _failures := 0

func _initialize() -> void:
	_verify.call_deferred()

func _check(ok: bool, label: String) -> void:
	if not ok:
		_failures += 1
		printerr("FAIL ", label)

func _verify() -> void:
	var pair := Pair.new(42)
	var reverse := Pair.new(42)
	if pair.state.get("map_id") != "town_v02" or pair.state.get("phase") != "playing":
		printerr("FAIL 無法建立小鎮 v02 對局")
		quit(1)
		return
	var original := var_to_bytes([pair.state, pair.controllers, pair.yaw])
	var tick := int(pair.state["tick"])
	var invalid := [{}, {"S1": "q"}, {"R": "r"}, {"S1": "q", "S2": "w"}, {"S1": "q", "R": "w", "S2": "."}, {"S1": "f", "R": "r"}, {"S1": "q", "R": 119}]
	for batch: Dictionary in invalid:
		var rejected := pair.apply_batch(batch)
		_check(rejected == {"accepted": false, "ticks": 0, "tick": tick}, "拒絕無效批次：%s" % str(batch))
		_check(var_to_bytes([pair.state, pair.controllers, pair.yaw]) == original, "拒絕後裁判、Bot 記憶與視角保持不變")
	var result := pair.apply_batch({"S1": "q", "R": "r"})
	var reverse_result := reverse.apply_batch({"R": "r", "S1": "q"})
	_check(result == {"accepted": true, "ticks": 6, "tick": tick + 6}, "合法批次共同推進 6 個 tick")
	_check(reverse_result == result, "反序批次回傳同一結算結果")
	_check(is_equal_approx(float(pair.yaw["S1"]), -PI + deg_to_rad(12.0)), "求生者只左轉一次")
	_check(is_equal_approx(float(pair.yaw["R"]), -deg_to_rad(12.0)), "監管者只右轉一次")
	for id: String in ["S1", "S2", "S3", "S4", "R"]:
		var actor := StationRules.get_player(pair.state, id)
		var other := StationRules.get_player(reverse.state, id)
		_check(Vector2(actor["x"], actor["y"]).is_equal_approx(Vector2(other["x"], other["y"])), "反序批次不影響角色位置：" + id)
	var start := StationRules.get_player(pair.state, "S1")
	var origin := Vector2(start["x"], start["y"])
	var moved := pair.apply_batch({"S1": "w", "R": "."})
	var actor := StationRules.get_player(pair.state, "S1")
	_check(moved == {"accepted": true, "ticks": 6, "tick": tick + 12}, "可連續結算下一批")
	_check(origin.distance_to(Vector2(actor["x"], actor["y"])) > 0.05, "轉向後的前進產生位移")
	print("TOWN_PIXEL_PAIR ", "PASS" if _failures == 0 else "FAIL", " failures=", _failures)
	quit(0 if _failures == 0 else 1)
