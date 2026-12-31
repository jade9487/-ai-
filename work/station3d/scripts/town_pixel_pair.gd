extends RefCounted
## 小鎮像素批次裁判核心；預設兩席，也可啟用全部五席。所有欄位都留在裁判端，不是參賽介面。

const SEATS := ["S1", "R"]
const ALL_SEATS := ["S1", "S2", "S3", "S4", "R"]
const PAUSED_STATES := ["chaired", "carried", "escaped", "eliminated"]
const COMMON_KEYS := [".", "w", "a", "s", "d", "e", "q", "r"]
const TURN_TICKS := 6
const STEP := 1.0 / 60.0

var state: Dictionary
var controllers: Dictionary
var yaw := {}
var full_roster: bool

func _init(seed: int = 42, five_seats: bool = false, smoke_seconds: float = 0.0) -> void:
	full_roster = five_seats
	for seat: String in registered_seats():
		yaw[seat] = 0.0 if seat == "R" else -PI
	var opts := {"seed": seed, "map_id": "town_v02"}
	if smoke_seconds > 0.0:
		opts["config"] = {"time_limit": smoke_seconds}
	state = StationRules.create_match(opts)
	controllers = StationBots.create_controllers("normal")

func registered_seats() -> Array:
	return (ALL_SEATS if full_roster else SEATS).duplicate()

func response_seats() -> Array:
	if not full_roster:
		return registered_seats()
	var required := []
	for seat: String in ALL_SEATS:
		var actor := StationRules.get_player(state, seat)
		if not actor.is_empty() and (seat == "R" or actor.get("state") not in PAUSED_STATES):
			required.append(seat)
	return required

static func valid_key(seat: String, key: Variant) -> bool:
	return seat in ALL_SEATS and key is String and (key in COMMON_KEYS or (seat == "R" and key == "f"))

func _seat_input(seat: String, key: String) -> Dictionary:
	var angle := float(yaw[seat])
	var forward := Vector2(-sin(angle), -cos(angle))
	var right := Vector2(cos(angle), -sin(angle))
	var move := forward * float(int(key == "w") - int(key == "s"))
	move += right * float(int(key == "d") - int(key == "a"))
	var input := {"move_x": move.x, "move_y": move.y, "interact": key == "e"}
	if seat == "R":
		input["aim"] = atan2(forward.y, forward.x)
		input["attack"] = key == "f"
	return input

func apply_batch(keys: Dictionary) -> Dictionary:
	var tick_before := int(state.get("tick", 0))
	var required := response_seats()
	if state.get("phase") != "playing" or keys.size() != required.size():
		return {"accepted": false, "ticks": 0, "tick": tick_before}
	# 未完成驗證前，不改相機、Bot 記憶或裁判狀態。
	for seat: String in required:
		if not valid_key(seat, keys.get(seat)):
			return {"accepted": false, "ticks": 0, "tick": tick_before}
	for seat: String in required:
		var key: String = keys[seat]
		if key == "q" or key == "r":
			var angle := float(yaw[seat]) + deg_to_rad(12.0 if key == "q" else -12.0)
			yaw[seat] = wrapf(angle, -PI, PI)
	for _tick in range(TURN_TICKS):
		if state["phase"] != "playing":
			break
		var inputs := {}
		for seat: String in required:
			if full_roster and seat != "R" and StationRules.get_player(state, seat).get("state") in PAUSED_STATES:
				continue
			inputs[seat] = _seat_input(seat, keys[seat])
		for survivor: Dictionary in StationRules.survivor_list(state):
			var id := str(survivor["id"])
			if not full_roster and id != "S1":
				inputs[id] = StationBots.step_survivor(state, survivor, controllers[id])
		StationRules.step(state, inputs, STEP)
	var tick_after := int(state["tick"])
	return {"accepted": true, "ticks": tick_after - tick_before, "tick": tick_after}
