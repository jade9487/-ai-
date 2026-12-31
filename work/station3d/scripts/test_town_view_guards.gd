extends SceneTree
## godot --headless --path work/station3d -s res://scripts/test_town_view_guards.gd

var _failures := 0

func _initialize() -> void:
	create_timer(15.0).timeout.connect(func():
		push_error("TOWN_VIEW_GUARDS：測試逾時")
		quit(2)
	)
	_verify.call_deferred()

func _check(ok: bool, label: String) -> void:
	if not ok:
		_failures += 1
		printerr("FAIL ", label)

func _has_label(node: Node, keyword: String) -> bool:
	if node is Label3D and keyword in node.text:
		return true
	for child in node.get_children():
		if _has_label(child, keyword):
			return true
	return false

func _verify() -> void:
	var state := StationRules.create_match({"seed": 42, "map_id": "town_v02", "hunter_role": "cerberus"})
	if state.is_empty() or StationRules.regulator_of(state).get("char_id") != "cerberus":
		push_error("TOWN_VIEW_GUARDS：測試需要小鎮 v02 與三頭犬")
		quit(1)
		return
	var world := World.new()
	root.add_child(world)
	var skill_root: Node = world._skill_root
	var hunter := StationRules.regulator_of(state)
	hunter["mark_target"] = "S2"
	hunter["mark_progress"] = 2.2
	world.set_wide_aim_pos(Vector2(41.5, 39.5))
	var machine_id := str(state["machines"][0]["id"])
	world.set_wide_aim_target(machine_id)
	world.sync(state, "regulator", 0.0, 0.0, "R", {})
	_check(world.actors["R"].visible, "監管者可見自己的模型")
	_check(_has_label(skill_root, "烈波落點"), "監管者可見私人選點")
	var machine_label: Label3D = world.machines[machine_id]["label"]
	_check(machine_label.visible and machine_label.text == "▼ 選中 %s ▼" % machine_id, "監管者可見封印石選中標籤")
	_check(_has_label(skill_root, "凝視鎖定"), "監管者可見鎖定提示")
	for id: String in ["S1", "S2", "S3", "S4"]:
		_check(not world.actors[id].visible and not world.actor_xrays[id]["root"].visible, "空觀測隱藏敵方及輪廓：" + id)
	world.sync(state, "spectator", 0.0, 0.0, "", {})
	_check(world.actors["R"].visible and world.actors["S1"].visible, "全局觀戰保留角色")
	_check(not _has_label(skill_root, "烈波落點"), "觀戰同拍移除私人選點")
	_check(machine_label.visible and "選中" not in machine_label.text, "觀戰同拍恢復封印石一般標籤")
	_check(_has_label(skill_root, "凝視鎖定"), "全局觀戰保留鎖定提示")
	for id: String in ["S2", "S1"]:
		world.sync(state, "regulator", 0.0, 0.0, "R", {})
		world.sync(state, "survivor", 0.0, 0.0, id, StationRules.observe_for_survivor(state, id))
		_check(not _has_label(skill_root, "烈波落點") and not _has_label(skill_root, "凝視鎖定"), "求生者同拍不見私人提示：" + id)
		_check(machine_label.visible and "選中" not in machine_label.text, "求生者同拍恢復封印石一般標籤：" + id)
	world.sync(state, "survivor", 0.0, 0.0, "S1", {})
	_check(world.actors["S1"].visible and not world.actors["R"].visible, "求生者空觀測隱藏監管者")
	world.sync(state, "regulator", 0.0, 0.0, "R", {})
	world.reset_round()
	_check(skill_root.get_child_count() == 0, "重開立即清除技能節點")
	world.sync(state, "regulator", 0.0, 0.0, "R", StationRules.observe_for_regulator(state))
	_check(not _has_label(skill_root, "烈波落點"), "重開後不重建舊選點")
	_check(machine_label.visible and machine_label.text == machine_id, "重開後監管者只見封印石 ID")
	print("TOWN_VIEW_GUARDS ", "PASS" if _failures == 0 else "FAIL", " failures=", _failures)
	quit(0 if _failures == 0 else 1)
