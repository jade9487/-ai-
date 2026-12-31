extends SceneTree
## 競賽陪練工作程序：讀 --jobs=<json> / --out=<jsonl> / --replays=<res 相對目錄>，
## 逐場跑 Bot vs Bot（含 ReplayIO 黑盒子稽核），每場寫一行 JSON 結果到 --out。
## 由 tools/competition.py 呼叫；單程序同步跑完即 quit(0)。

const ReplayIO = preload("res://scripts/replay_io.gd")
const StationRoles = preload("res://scripts/roles.gd")
const STEP := 1.0 / 60.0
const MAX_TICKS := 60 * 700

func _initialize() -> void:
	var args: Dictionary = _parse_args()
	var jobs_path: String = str(args.get("jobs", ""))
	var out_path: String = str(args.get("out", ""))
	var replay_dir: String = str(args.get("replays", ".playtest/competition/replays"))
	var save_mode: String = str(args.get("save", "auto")) # auto | all | none
	if jobs_path == "" or out_path == "":
		printerr("[arena_comp] need --jobs= and --out=")
		quit(2)
		return
	var fa := FileAccess.open(jobs_path, FileAccess.READ)
	if fa == null:
		printerr("[arena_comp] cannot open jobs: " + jobs_path)
		quit(2)
		return
	var parsed: Variant = JSON.parse_string(fa.get_as_text())
	fa.close()
	if not (parsed is Array):
		printerr("[arena_comp] jobs json is not an array")
		quit(2)
		return
	var jobs: Array = parsed
	StationRules.ensure_map()
	var done := 0
	for jv in jobs:
		if not (jv is Dictionary):
			continue
		var job: Dictionary = jv
		var res: Dictionary = _run_job(job, replay_dir, save_mode)
		_append_jsonl(out_path, res)
		done += 1
		print("[arena_comp] %s %s t=%.1f anom=%d wall=%dms" % [str(res["id"]), str(res["result"]), float(res["time"]), int(res["anom_total"]), int(res["wall_ms"])])
	print("[arena_comp] done %d jobs" % done)
	quit(0)

func _parse_args() -> Dictionary:
	var d := {}
	for a in OS.get_cmdline_user_args():
		var s: String = str(a)
		if not s.begins_with("--"):
			continue
		var body: String = s.substr(2)
		var eq: int = body.find("=")
		if eq >= 0:
			d[body.substr(0, eq)] = body.substr(eq + 1)
		else:
			d[body] = "1"
	return d

func _append_jsonl(path: String, res: Dictionary) -> void:
	var f: FileAccess = null
	if FileAccess.file_exists(path):
		f = FileAccess.open(path, FileAccess.READ_WRITE)
		if f != null:
			f.seek_end()
	else:
		f = FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		printerr("[arena_comp] cannot write out: " + path)
		return
	f.store_line(JSON.stringify(res))
	f.close()

func _as_str_arr(v: Variant) -> Array:
	var out: Array = []
	if v is Array:
		for x in v:
			out.append(str(x))
	return out

func _run_job(job: Dictionary, replay_dir: String, save_mode: String) -> Dictionary:
	var t0: int = Time.get_ticks_msec()
	var seed_v: int = int(job.get("seed", 101))
	var hunter: String = str(job.get("hunter", "wave_warden"))
	var survs: Array = _as_str_arr(job.get("survivors", ["revenant", "rockwall_guardian", "knight", "gale_feather"]))
	var difficulty: String = str(job.get("difficulty", "hard"))
	var opts: Dictionary = {
		"seed": seed_v,
		"hunter_role": hunter,
		"survivor_roles": survs
	}
	if job.has("basement") and str(job["basement"]) in ["nw", "se"]:
		opts["basement"] = str(job["basement"])
	if job.has("map_id") and str(job["map_id"]) != "":
		opts["map_id"] = str(job["map_id"])
	if job.has("hunter_trait"):
		opts["hunter_trait"] = str(job["hunter_trait"])
	if job.has("talents") and job["talents"] is Dictionary:
		var tm: Dictionary = job["talents"]
		var presets: Array = []
		for sid in ["S1", "S2", "S3", "S4"]:
			presets.append(str(tm.get(sid, "")))
		opts["survivor_talents"] = presets
	if bool(job.get("use_grid", true)):
		var sc: Array = StationRoles.bot_pick_survivor_cells(seed_v)
		var hc: int = StationRoles.bot_pick_hunter_cell(sc, seed_v)
		opts["surv_cells"] = sc
		opts["hunter_cell"] = hc
	var st: Dictionary = StationRules.create_match(opts)
	if st.is_empty():
		return {"id": str(job.get("id", "")), "error": "create_match failed"}
	var ctrl_opts: Dictionary = {}
	if job.has("hunter_tier"):
		ctrl_opts["hunter_tier"] = str(job["hunter_tier"])
	if job.has("survivor_tier"):
		ctrl_opts["survivor_tier"] = str(job["survivor_tier"])
	if bool(job.get("survivor_passive", false)):
		ctrl_opts["survivor_passive"] = true
	var ctrls: Dictionary = StationBots.create_controllers(difficulty, ctrl_opts)
	var rep := ReplayIO.new()
	rep.begin(st, "regulator", difficulty, true, -1)
	var ticks := 0
	var tick_cap: int = int(job.get("tick_cap", MAX_TICKS))
	while str(st.get("phase", "")) == "playing" and ticks < tick_cap:
		var inps: Dictionary = {}
		var intents: Dictionary = {}
		inps["R"] = StationBots.step_regulator(st, ctrls["R"])
		intents["R"] = str(ctrls["R"].get("intent", ""))
		for s in StationRules.survivor_list(st):
			var sid: String = str(s["id"])
			inps[sid] = StationBots.step_survivor(st, s, ctrls[sid])
			intents[sid] = str(ctrls[sid].get("intent", ""))
		StationRules.step(st, inps, STEP)
		rep.observe_tick(st, inps, STEP, intents)
		ticks += 1
	var anoms: Array = rep.get_anomalies()
	var counts: Dictionary = {}
	var crit := 0
	var high := 0
	var compact: Array = []
	for av in anoms:
		if not (av is Dictionary):
			continue
		var a: Dictionary = av
		var code: String = str(a.get("code", "?"))
		counts[code] = int(counts.get(code, 0)) + 1
		var sev: String = str(a.get("severity", ""))
		if sev == "CRITICAL":
			crit += 1
		elif sev == "HIGH":
			high += 1
		if compact.size() < 18:
			compact.append({"t": a.get("t", 0.0), "code": code, "sev": sev, "actor": str(a.get("actor", "")), "msg": str(a.get("msg", ""))})
	var stats: Dictionary = st.get("stats", {})
	var res: Dictionary = {
		"id": str(job.get("id", "")),
		"seed": seed_v,
		"hunter": hunter,
		"survivors": survs,
		"difficulty": difficulty,
		"hunter_trait": str(job.get("hunter_trait", "blink")),
		"basement": str(st.get("active_basement", "")),
		"bo1": st.get("bo1", null) != null,
		"result": str(st.get("result", "")),
		"reason": str(st.get("reason", "")),
		"outcome_code": str(st.get("outcome_code", "")),
		"time": snappedf(float(st.get("time", 0.0)), 0.1),
		"machines_done": int(st.get("machines_done", 0)),
		"escaped": int(st.get("escaped", 0)),
		"eliminated": int(st.get("eliminated", 0)),
		"hits": int(stats.get("hits", 0)),
		"downs": int(stats.get("downs", 0)),
		"chairs": int(stats.get("chairs", 0)),
		"rescues": int(stats.get("rescues", 0)),
		"heals": int(stats.get("heals", 0)),
		"pallet_stuns": int(stats.get("pallet_stuns", 0)),
		"vaults": int(stats.get("vaults", 0)),
		"anom_total": anoms.size(),
		"anom_crit": crit,
		"anom_high": high,
		"anom_counts": counts,
		"anomalies": compact,
		"ticks": ticks,
		"wall_ms": Time.get_ticks_msec() - t0
	}
	var want_save: bool = false
	if save_mode == "all":
		want_save = true
	elif save_mode != "none" and (bool(job.get("save", false)) or anoms.size() > 0):
		want_save = true
	if want_save:
		var stem: String = str(job.get("id", "job"))
		if not stem.begins_with("comp_"):
			stem = "comp_" + stem
		var saved: Dictionary = rep.save_match(st, replay_dir, "end", stem, {"comp_job": job})
		if bool(saved.get("ok", false)):
			res["replay_stem"] = stem
	return res
