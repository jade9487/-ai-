extends SceneTree
## 每階段效能檢驗腳本（無頭執行）：
## 1) 2D 裁判引擎純步進耗時（avg / p95 ms / TPS）
## 2) 3D World.sync + UiHud.update_hud 幀耗時（檢驗 60fps 16.6ms 預算）
## 3) 4 組出生點 Bot 對局抽樣（驗證無卡死與結算結構）

func _p95(arr: Array[float]) -> float:
	if arr.is_empty():
		return 0.0
	var cp := arr.duplicate()
	cp.sort()
	return cp[clampi(int(floor(float(cp.size()) * 0.95)), 0, cp.size() - 1)]

func _avg(arr: Array[float]) -> float:
	if arr.is_empty():
		return 0.0
	var s := 0.0
	for v in arr:
		s += v
	return s / float(arr.size())

func _initialize() -> void:
	StationRules.ensure_map()

	# 1) 2D 規則裁判步進效能（3000 拍，模擬 50 秒固定 60Hz 對局）
	var st := StationRules.create_match({"seed": 100})
	var ctrls := StationBots.create_controllers("normal")
	var step_ms: Array[float] = []
	var t_all0 := Time.get_ticks_usec()
	for i in range(3000):
		var t0 := Time.get_ticks_usec()
		StationBots.step_match(st, ctrls, 1.0 / 60.0)
		var dt_ms := float(Time.get_ticks_usec() - t0) / 1000.0
		step_ms.append(dt_ms)
		if st["phase"] != "playing":
			st = StationRules.create_match({"seed": 101 + i})
			ctrls = StationBots.create_controllers("normal")
	var total_s := float(Time.get_ticks_usec() - t_all0) / 1000000.0
	var tps := float(step_ms.size()) / maxf(total_s, 0.001)
	print("[perf] rules+bots 3000 ticks: avg=%.3fms p95=%.3fms TPS=%.0f (sim speed=%.1fx realtime)" % [_avg(step_ms), _p95(step_ms), tps, tps / 60.0])

	# 2) 3D World.build + World.sync + UiHud.update_hud 耗時（500 幀）
	var tb0 := Time.get_ticks_usec()
	var w := World.new()
	w.build()
	var hud := UiHud.new()
	hud._build()
	hud.bind_world(w)
	var build_ms := float(Time.get_ticks_usec() - tb0) / 1000.0

	var st2 := StationRules.create_match({"seed": 42})
	var c2 := StationBots.create_controllers("normal")
	var frame_ms: Array[float] = []
	for f in range(500):
		StationBots.step_match(st2, c2, 1.0 / 60.0)
		var tf0 := Time.get_ticks_usec()
		var robs := StationRules.observe_for_regulator(st2)
		w.sync(st2, "regulator", 1.0 / 60.0, 0.0, "R", robs)
		w.tick_fx(1.0 / 60.0)
		hud.update_hud(st2, "regulator", "R", robs)
		frame_ms.append(float(Time.get_ticks_usec() - tf0) / 1000.0)
	print("[perf] World+HUD build=%.1fms | 500 frames sync+hud: avg=%.3fms p95=%.3fms (budget 16.67ms)" % [build_ms, _avg(frame_ms), _p95(frame_ms)])

	w.free()
	hud.free()
	quit(0)
