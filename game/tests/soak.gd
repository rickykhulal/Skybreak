extends SceneTree

## Run a real-time gameplay soak. Defaults to one hour. Short validation runs can
## pass `-- --seconds=5`, or set SKYBREAK_SOAK_SECONDS for the same override.
const SAVE_STORE = preload("res://core/save_store.gd")
const SAVE_PATH = "user://skybreak-soak-profile.json"
class PhysicsActionRunner extends Node:
	var pending_action: Callable
	func _physics_process(_delta: float) -> void:
		if not pending_action.is_valid(): return
		var action = pending_action
		pending_action = Callable()
		action.call()
var game
var runner
var failures = 0
var checks = 0
var save_checks = 0
var baseline_memory = 0.0
var peak_memory = 0.0
var baseline_objects = 0
var peak_objects = 0
var started_ms = 0
var duration_seconds = 3600.0

func _initialize() -> void:
	run.call_deferred()

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error("Soak check failed: " + message)

func requested_duration() -> float:
	var env_value = OS.get_environment("SKYBREAK_SOAK_SECONDS")
	if not env_value.is_empty() and env_value.is_valid_float():
		return maxf(1.0, env_value.to_float())
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seconds="):
			var value = arg.get_slice("=", 1)
			if value.is_valid_float():
				return maxf(1.0, value.to_float())
	return 3600.0

func clear_probe_files() -> void:
	for suffix in ["", ".bak", ".tmp"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH + suffix))

func memory_mib() -> float:
	return float(Performance.get_monitor(Performance.MEMORY_STATIC)) / 1048576.0

func checkpoint_save() -> void:
	save_checks += 1
	var payload = {"sequence": save_checks, "credits": 125 + save_checks, "mission": game.mission.id}
	var wrote = SAVE_STORE.write_json(SAVE_PATH, payload, 2)
	var current = SAVE_STORE.read_json(SAVE_PATH, 2)
	check(wrote and current.found and not current.recovered, "profile probe writes and reads")
	check(int(current.data.get("sequence", -1)) == save_checks, "profile probe preserves the newest sequence")
	if save_checks > 1:
		var previous = SAVE_STORE.read_json(SAVE_PATH + ".bak", 2)
		check(previous.found and int(previous.data.get("sequence", -1)) == save_checks - 1, "profile probe retains the previous-good backup")

func sample_runtime(elapsed: float) -> void:
	var mem = memory_mib()
	var objects = int(Performance.get_monitor(Performance.OBJECT_COUNT))
	if peak_memory < mem: peak_memory = mem
	if peak_objects < objects: peak_objects = objects
	check(mem > 0.0 and is_finite(mem), "memory monitor stays valid")
	check(game.flight.pos.is_finite() and game.flight.basis.is_finite(), "flight transform stays finite")
	check(game.camera.global_transform.is_finite(), "camera transform stays finite")
	check(game.mission.id >= 0 and game.mission.id <= 7, "mission state stays in range")
	print("SOAK elapsed=%.1f/%.1fs mission=%d state=%s memory=%.1fMiB objects=%d" % [elapsed, duration_seconds, game.mission.id, game.state, mem, objects])

func stress_scene(mission_id: int) -> void:
	game.start(mission_id)
	var wingman = game.squad.spawn("Wasp", 1, game.flight.pos + Vector3(-90, 15, 50))
	var hostile = game.squad.spawn("Talon", 0, game.flight.pos + Vector3(0, 35, -950))
	game.squad.issue_wingman_order("attack" if mission_id % 2 == 0 else "cover")
	game.squad.target = hostile
	game.effects.flare(game.flight.pos + Vector3.UP * 3.0, game.flight.basis)
	game.effects.explode(game.flight.pos + Vector3(30, 18, -120), "aircraft", 0.7)
	check(wingman.hp > 0.0 and hostile.hp > 0.0 and game.state == "playing", "stress scene initializes")

func run_in_physics(action: Callable) -> void:
	runner.pending_action = action
	while runner.pending_action.is_valid():
		await physics_frame

func run() -> void:
	duration_seconds = requested_duration()
	clear_probe_files()
	game = load("res://main.tscn").instantiate()
	game.testing = true
	game.settings.master = 0.0
	game.settings.gestures = false
	game.settings.mouse_aim = false
	game.pilot.path = SAVE_PATH
	root.add_child(game)
	await process_frame
	check(game.state == "menu" and is_instance_valid(game.player), "game starts at the menu")
	runner = PhysicsActionRunner.new()
	root.add_child(runner)
	await run_in_physics(Callable(self, "stress_scene").bind(0))
	baseline_memory = memory_mib()
	peak_memory = baseline_memory
	baseline_objects = int(Performance.get_monitor(Performance.OBJECT_COUNT))
	peak_objects = baseline_objects
	started_ms = Time.get_ticks_msec()
	var next_sample = 10.0
	var next_save = 60.0
	var next_scene = 45.0
	var scene_index = 1
	var last_report = 0.0
	while true:
		await process_frame
		var elapsed = float(Time.get_ticks_msec() - started_ms) / 1000.0
		if elapsed >= duration_seconds: break
		if elapsed >= next_sample:
			sample_runtime(elapsed)
			next_sample += 10.0
		if elapsed >= next_save:
			checkpoint_save()
			next_save += 60.0
		if elapsed >= next_scene:
			await run_in_physics(Callable(self, "stress_scene").bind(scene_index % 8))
			scene_index += 1
			next_scene += 45.0
		if elapsed - last_report >= 300.0:
			print("SOAK progress %.1f minutes, peak memory %.1f MiB, peak objects %d" % [elapsed / 60.0, peak_memory, peak_objects])
			last_report = elapsed
	checkpoint_save()
	check(game.flight.pos.is_finite() and game.camera.global_transform.is_finite(), "final transforms stay finite")
	var final_memory = memory_mib()
	var final_objects = int(Performance.get_monitor(Performance.OBJECT_COUNT))
	print("SOAK complete duration=%.1fs checks=%d failures=%d saves=%d memory=%.1f/%.1f/%.1fMiB objects=%d/%d/%d" % [duration_seconds, checks, failures, save_checks, baseline_memory, peak_memory, final_memory, baseline_objects, peak_objects, final_objects])
	clear_probe_files()
	game.shutdown(1 if failures > 0 else 0)
