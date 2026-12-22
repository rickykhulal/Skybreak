extends SceneTree
# Run in isolation. Use actual mission, flight and squad code with a deterministic
# flat world, silent effects and controlled hits. No pilot file is touched.
var tuning
var settings = {"difficulty":1, "master":1.0, "sfx":1.0, "subtitles":true}
var flight = preload("res://core/flight.gd").new()
var squad = preload("res://core/squad.gd").new()
var mission = preload("res://core/mission.gd").new()
var pilot = preload("res://core/profile.gd").new()
var combat = self
var world = self
var fleet = self
var sound = self
var state = "playing"
var input = {"status":"offline"}
var controls = {}
var slice = 0
var ammo = 0
var bombs = 8
var missiles = 0
var flares = 0
var score = 0
var finishes = 0
var failures = 0
var checks = 0
var radio_lines = []

func _initialize(): call_deferred("run")
func level_of(_key): return 0
func make(_kind,_team): return Node3D.new()
func height_at(_x,_z): return 18.0
func animate(_model,_dt,_c,_gear,_power): return
func play_event(_key): return
func say_radio(line):
	radio_lines.append(line)
	check(line.length() <= 88 and not line.strip_edges().is_empty(), "radio line is concise")
func enemy_attack(_unit,_victim): return
func notify(_text): return
func finish(win, reason):
	state = "result"
	finishes += 1
	mission.won = win
	mission.result = reason

func check(condition, label):
	checks += 1
	if not condition:
		failures += 1
		printerr("FAIL ", label)

func begin(id):
	state = "playing"
	controls.clear()
	score = 0
	finishes = 0
	radio_lines.clear()
	squad.reset()
	flight.reset()
	mission.begin(id)
	check(mission.id == id and mission.stage == 0, "mode reset %d" % id)
	check(mission.annotate().length() <= 36 and mission.objective.length() <= 70, "display lengths %d" % id)
	check(radio_lines.size() == (1 if id < 6 else 0), "radio opener %d" % id)
	for m in mission.markers: check(typeof(m) == TYPE_VECTOR3, "marker type")

func completed(expected):
	mission.tick(1.0)
	check(state == "result" and mission.won == expected, "mission %d expected %s" % [mission.id, expected])
	check(finishes == 1, "single debrief")

func clear_contacts():
	for u in squad.units:
		if u.team == 0: u.hp = 0

func clear_relay_guards():
	for u in squad.units:
		if u.team == 0 and u != mission.focus: u.hp = 0

func test_checkpoint_restore() -> void:
	begin(0)
	check(mission.restore_checkpoint(1), "escort checkpoint restores")
	check(mission.stage == 1 and mission.protected.pos == mission.ESCORT_WAYPOINTS[0] and mission.protected.goal == mission.ESCORT_WAYPOINTS[1], "escort resumes at next deterministic leg")
	check(mission.hostile_count() == mission.ESCORT_GROUPS[1].size(), "escort checkpoint rebuilds current hunter group")
	begin(1)
	check(mission.restore_checkpoint(1), "relay checkpoint restores")
	check(mission.stage == 1 and mission.relay_index == 1 and Vector2(mission.focus.pos.x - flight.pos.x, mission.focus.pos.z - flight.pos.z).length() <= tuning.combat.drop_radius, "relay checkpoint rebuilds next site in its drop zone")
	check(mission.focus.hp == mission.RELAY_HEALTH and mission.hostile_count() == mission.RELAY_GUARDS[1].size() + 1, "relay checkpoint rebuilds full site and defenders")
	begin(2)
	check(mission.restore_checkpoint(1), "intercept checkpoint restores")
	check(mission.stage == 1 and mission.wave == 1 and mission.hostile_count() == mission.INTERCEPT_GROUPS[0].size(), "intercept checkpoint rebuilds first active group")
	begin(3)
	check(mission.restore_checkpoint(2), "defense second-wave checkpoint restores")
	check(mission.wave == 2 and mission.stage == 2 and mission.hostile_count() == mission.DEFENSE_GROUPS[1].size(), "defense checkpoint has only second wave")
	begin(4)
	check(mission.restore_checkpoint(2), "course checkpoint restores")
	check(mission.stage == 2 and mission.markers.size() == mission.COURSE_POINTS.size() - 2, "course checkpoint removes cleared gates")
	check(flight.pos.distance_to(mission.markers[0]) > tuning.mission.course_radius, "course checkpoint starts before next gate")
	begin(5)
	check(mission.restore_checkpoint(1), "second escort screen checkpoint restores")
	check(mission.stage == 1 and mission.wave == 2 and mission.hostile_count() == mission.BOSS_SCREEN_GROUPS[1].size(), "boss checkpoint rebuilds second screen")
	begin(5)
	check(mission.restore_checkpoint(2), "exposed carrier checkpoint restores")
	check(mission.stage == 2 and mission.wave == 3 and mission.focus.hp == mission.focus.max_hp, "carrier checkpoint rebuilds exposed full-health phase")
	begin(5)
	check(mission.restore_checkpoint(3), "damaged carrier checkpoint restores")
	check(mission.stage == 3 and mission.feedback_stage == 1 and is_equal_approx(mission.focus.hp / mission.focus.max_hp, 0.45), "carrier checkpoint rebuilds below-half phase")
	begin(6)
	check(not mission.restore_checkpoint(1), "non-campaign mode rejects checkpoint restore")

func run():
	tuning = JSON.parse_string(FileAccess.get_file_as_string("res://data/tuning.json"))
	flight.cfg = tuning.flight
	var radio_sound = preload("res://core/sound.gd").new()
	radio_sound.game = self
	radio_sound.say_radio("Flight control test.")
	check(radio_sound.subtitle_line == "Flight control test." and radio_sound.subtitle_timer > 0, "radio cue appears as a subtitle")
	settings.subtitles = false
	radio_sound.say_radio("Hidden subtitle test.")
	check(radio_sound.subtitle_line.is_empty(), "radio cue respects subtitle setting")
	settings.subtitles = true
	radio_sound.free()
	root.add_child(squad)
	squad.setup(self)
	mission.setup(self)
	test_checkpoint_restore()
	begin(0)
	mission.protected.hp = 0
	completed(false)
	begin(0)
	mission.stage = 2
	mission.protected.goal = mission.ESCORT_WAYPOINTS[2]
	mission.protected.pos = mission.protected.goal
	clear_contacts()
	mission.protected.hp = mission.protected.max_hp * 0.49
	completed(false)
	begin(0)
	mission.stage = 2
	mission.protected.goal = mission.ESCORT_WAYPOINTS[2]
	mission.protected.pos = mission.protected.goal
	clear_contacts()
	mission.protected.hp = mission.protected.max_hp * 0.5
	completed(true)
	begin(0)
	mission.protected.pos = mission.protected.goal
	clear_contacts()
	mission.tick(0.1)
	check(mission.stage == 1 and mission.hostile_count() == mission.ESCORT_GROUPS[1].size() and radio_lines.size() == 2, "escort advances after first waypoint group clears")
	mission.protected.pos = mission.protected.goal
	clear_contacts()
	mission.tick(0.1)
	check(mission.stage == 2 and mission.hostile_count() == mission.ESCORT_GROUPS[2].size(), "escort advances through second route leg")
	mission.protected.pos = mission.protected.goal
	clear_contacts()
	completed(true)
	begin(1)
	mission.tick(mission.limit + 1)
	completed(false)
	begin(1)
	flight.pos = mission.focus.pos + Vector3.UP * 200
	mission.tick(0.1)
	check("Drop 2 more" in mission.objective and mission.stage == 0 and radio_lines.size() == 2, "zone prompt and radio callout")
	mission.tick(0.1)
	flight.pos = mission.focus.pos + Vector3.RIGHT * 1000
	mission.tick(0.1)
	flight.pos = mission.focus.pos + Vector3.UP * 200
	mission.tick(0.1)
	check(radio_lines.size() == 2, "drop-zone callout is one-shot")
	mission.focus.hp -= 9999.0
	mission.tick(0.1)
	check(mission.relay_hits == 1 and mission.focus.hp > 0, "relay records first accurate payload hit")
	mission.focus.hp -= 9999.0
	clear_relay_guards()
	mission.tick(0.1)
	check(mission.relay_index == 1 and mission.stage == 1 and mission.hostile_count() > 0 and bombs >= 2, "relay transition requires payload pair and clears defenders")
	begin(2)
	check(mission.hostile_count() == 0 and mission.roster.size() == 3, "unidentified group")
	mission.tick(4)
	check(mission.hostile_count() == mission.INTERCEPT_GROUPS[0].size() and radio_lines.size() == 2, "identification and radio callout")
	mission.tick(0.1)
	check(radio_lines.size() == 2, "identification callout is one-shot")
	clear_contacts()
	mission.tick(0.1)
	check(mission.wave == 2 and mission.hostile_count() == mission.INTERCEPT_GROUPS[1].size(), "intercept opens second group after first clears")
	clear_contacts()
	mission.tick(0.1)
	check(mission.wave == 3 and mission.hostile_count() == mission.INTERCEPT_GROUPS[2].size(), "intercept opens final group after second clears")
	clear_contacts()
	completed(true)
	begin(2)
	mission.tick(4)
	mission.tick(mission.limit)
	completed(false)
	begin(3)
	mission.protected.hp = 0
	completed(false)
	begin(3)
	mission.protected.hp = mission.protected.max_hp * 0.49
	mission.time = mission.limit
	completed(false)
	begin(3)
	clear_contacts()
	mission.tick(0.2)
	check(mission.wave == 2 and mission.stage == 2 and mission.hostile_count() == mission.DEFENSE_GROUPS[1].size() and radio_lines.size() == 2, "defense transitions only after first wave clears")
	mission.tick(0.1)
	check(radio_lines.size() == 2, "reinforcement callout is one-shot")
	for next_wave in range(2, mission.DEFENSE_GROUPS.size()):
		clear_contacts()
		mission.tick(0.1)
		check(mission.wave == next_wave + 1 and mission.hostile_count() == mission.DEFENSE_GROUPS[next_wave].size(), "defense phase %d spawns after previous wave clears" % (next_wave + 1))
	clear_contacts()
	completed(true)
	begin(4)
	mission.tick(mission.limit + 1)
	completed(false)
	begin(4)
	for i in mission.COURSE_POINTS.size():
		flight.pos = mission.markers[0]
		mission.tick(0.016)
		check(mission.stage == i + 1, "gate %d" % i)
		if i == 5: check(radio_lines.size() == 2, "course leg radio callout")
	completed(true)
	begin(5)
	mission.tick(mission.limit + 1)
	completed(false)
	begin(5)
	clear_contacts()
	mission.tick(0.1)
	check(mission.stage == 1 and mission.hostile_count() == mission.BOSS_SCREEN_GROUPS[1].size(), "boss exposes second escort screen after first clears")
	clear_contacts()
	mission.tick(0.1)
	check(mission.stage == 2 and mission.focus.kind == "Leviathan", "boss exposed after second escort screen")
	mission.focus.hp = 0
	completed(true)
	begin(5)
	clear_contacts()
	mission.tick(0.1)
	clear_contacts()
	mission.tick(0.1)
	mission.focus.hp = mission.focus.max_hp * 0.4
	mission.tick(0.1)
	check("below half strength" in mission.objective and mission.stage == 3 and radio_lines.size() == 4, "carrier damage feedback and radio callout")
	mission.tick(0.1)
	check(mission.feedback_stage == 1 and radio_lines.size() == 4, "carrier damage feedback is one-shot")
	mission.focus.hp = 0
	completed(true)
	begin(6)
	mission.tick(2000)
	check(state == "playing" and squad.units.is_empty(), "free flight stays clear")
	begin(7)
	check(mission.wave == 1 and mission.hostile_count() == 2, "first wave")
	clear_contacts()
	mission.tick(0.1)
	check(ammo > 0 and score > 0, "resupply")
	var saved_score = score
	mission.tick(tuning.mission.arena_break)
	check(mission.wave == 2 and mission.hostile_count() == 3 and score == saved_score, "second wave")
	settings.gestures = false
	begin(8)
	check("Mouse aim" in mission.info().brief, "mouse flight guidance")
	check("GESTURE" not in mission.objective.to_upper() and "KEYBOARD" in mission.objective.to_upper(), "keyboard-first training copy")
	var hidden_gestures = true
	for lesson_index in mission.LESSON_COUNT:
		var lesson_text: String = mission.lesson_text(lesson_index)
		hidden_gestures = hidden_gestures and "GESTURE" not in lesson_text.to_upper() and lesson_text.length() <= 70
	check(hidden_gestures, "all disabled-gesture lessons remain concise")
	settings.gestures = true
	begin(8)
	check("GESTURE" in mission.objective.to_upper(), "gesture training copy when enabled")
	var enabled_gestures = true
	for lesson_index in mission.LESSON_COUNT:
		var lesson_text: String = mission.lesson_text(lesson_index)
		var gesture_optional = lesson_index == 16 # Mouse aim is a cursor lesson, so it has no hand gesture hint.
		enabled_gestures = enabled_gestures and (gesture_optional or "GESTURE" in lesson_text.to_upper()) and lesson_text.length() <= 70
	check(enabled_gestures, "all enabled-gesture lessons remain concise")
	settings.gestures = false
	mission.tick(3.1)
	check(mission.stage == 1, "keyboard start")
	for cmd in [{"roll":1}, {"roll":-1}, {"pitch":1}, {"pitch":-1}, {"yaw":1}, {"yaw":-1},
			{"throttle":1}, {"throttle":-1}, {"boost":true}, {"gear":true}, {"gun":true}, {"lock":true},
			{"missile":true}, {"flare":true}, {"next":true}]:
		var before = mission.stage
		controls = cmd
		mission.tick(0.016)
		check(mission.stage == before + 1 and mission.objective.length() <= 70, "lesson %s" % str(cmd))
	check(mission.stage == 16 and "Mouse aim" in mission.objective, "mouse-aim lesson is explicit")
	controls = {"roll":0.7}
	mission.tick(0.016)
	check(mission.stage == 16, "mouse-aim lesson requires its setting")
	settings.mouse_aim = true
	mission.tick(0.016)
	check(mission.stage == 17 and "Assist" in mission.objective, "mouse-aim lesson accepts cursor steering")
	controls.clear()
	mission.tick(2.1)
	completed(true)
	print("Mission checks ", checks, ", failures = ", failures)
	squad.queue_free()
	await process_frame
	quit(failures)
