extends Node
## Original score, continuous aircraft beds and a fixed set of reusable cue players.

const BEDS = ["horizon", "pursuit", "engine", "wind", "cockpit", "exhaust"]
const GAIN = {"gun":0.32, "launch":0.42, "burst":0.54, "flare":0.33, "lock":0.105,
	"alarm":0.19, "radio":0.27, "click":0.15, "win":0.36, "fail":0.35}
const INTERVAL = {"gun":0.04, "burst":0.08, "alarm":0.75, "lock":0.4, "radio":4.0}
const BRIEF = [
	"Skybreak, escort is on station. Keep the convoy in sight.",
	"Skybreak, we have a visual on the island installation.",
	"Flight lead, inbound contacts just crossed the coast.",
	"Tower to Skybreak. The runway is still open.",
	"Course control here. Follow the gate markers through the valley.",
	"Flight lead, Leviathan is on our scopes.",
	"Tower to Skybreak. Clear skies. The airspace is yours.",
	"Arena control. First wave is inbound.",
	"Welcome to flight school. Follow the prompts on your display."
]
const CHATTER = [
	"Two here. I have the coastline in sight.",
	"Control to Skybreak. Telemetry looks good.",
	"Skybreak, this is tower. We have you on radar.",
	"Control, radio check. Reading you loud and clear."
]

var game
var players = {}
var cooldown = {}
var intensity = 0.0
var voice = ""
var speech_timer = 0.0
var chatter_timer = 0.0
var chatter_index = 0
var subtitle_line = ""
var subtitle_timer = 0.0
var started = false
var state_before = ""
var was_locked = false
var transient = 0.0
var pitch = 0.85
var voice_enabled = false

func setup(owner_game):
	game = owner_game
	voice_enabled = DisplayServer.get_name() != "headless" and ProjectSettings.get_setting("audio/general/text_to_speech", false)
	if voice_enabled:
		var voices = DisplayServer.tts_get_voices_for_language("en")
		if not voices.is_empty(): voice = voices[0]
	for key in BEDS + GAIN.keys():
		var path = "res://audio/%s.wav" % key
		if not ResourceLoader.exists(path):
			push_warning("Missing audio asset " + path)
			continue
		var track = load(path) as AudioStreamWAV
		if track == null: continue
		var player = AudioStreamPlayer.new()
		player.name = key
		player.volume_db = -80.0
		player.max_polyphony = 5 if key in ["gun", "burst"] else 2
		player.stream = track
		add_child(player)
		players[key] = player
		if key in BEDS:
			track.loop_mode = AudioStreamWAV.LOOP_FORWARD
			track.loop_begin = 0
			track.loop_end = roundi(track.get_length() * track.mix_rate)
		else:
			cooldown[key] = 0.0
	# Start both stems in the same frame and ride their gains without seeking.
	for key in BEDS:
		if players.has(key): players[key].play()

func level(key, amplitude):
	if players.has(key):
		players[key].volume_db = linear_to_db(maxf(0.0001, amplitude))

func fx_gain():
	return clampf(game.settings.master, 0, 1) * clampf(game.settings.sfx, 0, 1)

func set_volume():
	# Refresh live gain without advancing an audio timer during a settings edit.
	tick(0.0)
	# A short cue may already have finished. Keep idle channels consistent too.
	for key in GAIN: level(key, fx_gain() * GAIN[key])

func reset_music():
	# Both score stems keep their shared clock across scene transitions.
	intensity = 0.0
	transient = 0.0
	chatter_timer = 1.0
	started = false
	was_locked = false
	subtitle_line = ""
	subtitle_timer = 0.0
	for key in cooldown: cooldown[key] = 0.0
	set_volume()

func play_event(key):
	if not GAIN.has(key) or cooldown.get(key, 0) > 0: return
	cooldown[key] = INTERVAL.get(key, 0.0)
	if key in ["gun", "launch", "burst"]: transient = 3.4
	if key == "radio" and game.state == "playing":
		var line = CHATTER[chatter_index % CHATTER.size()]
		if not started:
			line = BRIEF[clampi(game.mission.id, 0, BRIEF.size() - 1)]
			started = true
		else:
			chatter_index += 1
		say_radio(line)
		return
	if fx_gain() < 0.001 or not players.has(key): return
	level(key, fx_gain() * GAIN[key])
	if key in ["gun", "burst", "flare"]: players[key].pitch_scale = randf_range(0.92, 1.06)
	players[key].play()

func say_radio(line: String) -> void:
	if line.strip_edges().is_empty(): return
	started = true
	cooldown.radio = maxf(cooldown.get("radio", 0.0), INTERVAL.radio)
	chatter_timer = 29.0 + 4.0 * (chatter_index % 3)
	if bool(game.settings.get("subtitles", true)) and game.state == "playing":
		subtitle_line = line
		subtitle_timer = 5.8
	else:
		subtitle_line = ""
		subtitle_timer = 0.0
	if fx_gain() > 0.01 and voice != "" and not DisplayServer.tts_is_speaking():
		speech_timer = 3.5
		DisplayServer.tts_speak(line, voice, roundi(56 * fx_gain()), 0.93, 1.13)
	if fx_gain() > 0.001 and players.has("radio"):
		level("radio", fx_gain() * GAIN["radio"])
		players.radio.play()

func tick(dt):
	var active = game.state == "playing"
	if not active or not bool(game.settings.get("subtitles", true)):
		subtitle_line = ""
		subtitle_timer = 0.0
	else:
		subtitle_timer = maxf(0.0, subtitle_timer - dt)
		if subtitle_timer <= 0.0: subtitle_line = ""
	var f = game.flight
	var fx = fx_gain()
	var music = clampf(game.settings.master, 0, 1) * clampf(game.settings.music, 0, 1)
	if game.state in ["result", "menu"] and state_before != game.state:
		started = false
		chatter_timer = 1.0
		cooldown.radio = 0.0
		transient = 0.0
		was_locked = false
	if not active or fx < 0.001:
		if voice != "" and speech_timer > 0: DisplayServer.tts_stop()
		speech_timer = 0.0
	state_before = game.state
	for key in cooldown:
		cooldown[key] = maxf(0.0, cooldown[key] - dt)
		if players.has(key) and players[key].playing: level(key, fx * GAIN[key])
	var pressure = 0.0
	var power = 0.0
	var air = 0.0
	var cabin = false
	var boost = false
	var in_flight = 0.0
	if active:
		in_flight = 1.0
		power = clampf(f.throttle * f.engine, 0, 1)
		air = clampf(f.speed / 300.0, 0, 1.4)
		cabin = game.camera_mode == 1
		boost = f.boost
		chatter_timer -= dt
		if chatter_timer <= 0: play_event("radio")
		if game.combat.locked and not was_locked: play_event("lock")
		was_locked = game.combat.locked
		if game.combat.incoming or f.stall: play_event("alarm")
		if transient > 0 or game.combat.incoming:
			pressure = 1.0
		else:
			for unit in game.squad.units:
				if unit.team == 0:
					pressure = maxf(pressure, clampf((3200 - f.pos.distance_to(unit.pos)) / 2100, 0, 1))
	transient = maxf(0, transient - dt)
	speech_timer = maxf(0, speech_timer - dt)
	intensity = move_toward(intensity, pressure, dt * (0.92 if pressure > intensity else 0.32))
	pitch = lerpf(pitch, 0.68 + power * 0.66 + float(boost) * 0.11, 1.0 - exp(-3.8 * dt))
	if players.has("engine"): players.engine.pitch_scale = pitch
	if players.has("wind"): players.wind.pitch_scale = 0.73 + air * 0.40
	if game.state == "pause": music *= 0.45
	if speech_timer > 0: music *= 0.60
	level("horizon", music * (0.28 - 0.07 * intensity))
	level("pursuit", music * 0.39 * intensity if active else 0.0)
	var outside = in_flight * fx * (0.44 if cabin else 1.0)
	level("engine", outside * (0.095 + 0.24 * power))
	level("wind", outside * 0.21 * pow(air, 1.55))
	level("cockpit", fx * (0.12 + 0.07 * power) if cabin else 0.0)
	level("exhaust", outside * (0.31 if boost else maxf(0.0, power - 0.91) * 1.75))

func _exit_tree():
	if voice != "" and speech_timer > 0: DisplayServer.tts_stop()
	for player in players.values():
		player.stop()
		player.stream = null
	players.clear()
