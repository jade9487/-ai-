extends SceneTree
## godot --headless --path work/station3d -s res://scripts/test_town_pixel_roster.gd

const Pair := preload("res://scripts/town_pixel_pair.gd")
var _failures := 0

func _initialize() -> void:
	_verify.call_deferred()

func _check(condition: bool, label: String) -> void:
	if not condition:
		_failures += 1
		printerr("FAIL ", label)

func _snapshot(pair: Pair) -> PackedByteArray:
	return var_to_bytes([pair.state, pair.controllers, pair.yaw])

func _verify() -> void:
	var pair := Pair.new(42, true)
	_check(pair.registered_seats() == ["S1", "S2", "S3", "S4", "R"], "註冊五個外部席位")
	_check(pair.response_seats() == pair.registered_seats(), "開局五席都須應答")
	var s1 := StationRules.get_player(pair.state, "S1")
	var s2 := StationRules.get_player(pair.state, "S2")
	var s3 := StationRules.get_player(pair.state, "S3")
	var s4 := StationRules.get_player(pair.state, "S4")
	var original := _snapshot(pair)
	_check(not pair.apply_batch({"S1": "q", "S2": ".", "S3": ".", "R": "."})["accepted"], "缺少在場席位時拒絕整批")
	_check(_snapshot(pair) == original, "缺席拒絕不改裁判、Bot 記憶或視角")
	for status: String in ["downed", "carried", "chaired", "injured"]:
		s2["state"] = status
		_check(("S2" in pair.response_seats()) == (status in ["downed", "injured"]), "可逆狀態的應答資格：" + status)
	s2["state"] = "healthy"
	s3["state"] = "escaped"
	s4["state"] = "eliminated"
	_check(pair.response_seats() == ["S1", "S2", "R"], "離場席位不須應答")
	_check(pair.registered_seats().size() == 5, "離場不改註冊席位")
	original = _snapshot(pair)
	_check(not pair.apply_batch({"S1": "q", "S2": ".", "S3": ".", "R": "."})["accepted"], "拒絕含離場席位的批次")
	_check(not pair.apply_batch({"S1": "q", "S3": ".", "R": "."})["accepted"], "拒絕席位數正確但以離場席替代在場席的批次")
	_check(_snapshot(pair) == original, "離場席送鍵不改裁判、Bot 記憶或視角")
	var controllers_before := var_to_bytes(pair.controllers)
	var s1_origin := Vector2(s1["x"], s1["y"])
	var inactive_angles := [pair.yaw["S3"], pair.yaw["S4"]]
	var tick := int(pair.state["tick"])
	var result := pair.apply_batch({"S1": "w", "S2": "q", "R": "."})
	_check(result == {"accepted": true, "ticks": 6, "tick": tick + 6}, "完整在場批次推進 6 個 tick")
	_check(Vector2(s1["x"], s1["y"]).distance_to(s1_origin) > 0.05, "外部席位前進")
	_check(is_equal_approx(float(pair.yaw["S2"]), -PI + deg_to_rad(12.0)), "S2 有獨立相機朝向")
	_check([pair.yaw["S3"], pair.yaw["S4"]] == inactive_angles, "離場席位不轉向")
	_check(var_to_bytes(pair.controllers) == controllers_before, "五席模式不執行內建 Bot")
	print("TOWN_PIXEL_ROSTER ", "PASS" if _failures == 0 else "FAIL", " failures=", _failures)
	quit(0 if _failures == 0 else 1)
