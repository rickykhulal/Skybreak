extends SceneTree
## Run via godot --headless --path game --script res://audio/test_audio.gd.

func _initialize():
	call_deferred("run")
	# A failed GDScript assertion stops its coroutine. Also fail the process for CI.
	create_timer(18.0).timeout.connect(func(): quit(1))

func wait_for_samples(capture):
	# Under load, the audio thread can start more than one simulated frame late.
	var deadline = Time.get_ticks_msec() + 4000
	while capture.get_frames_available() < 6144 and Time.get_ticks_msec() < deadline:
		await process_frame

func run():
	var sound = preload("res://core/sound.gd").new()
	root.add_child(sound)
	var g = {"settings":{"master":0.75, "music":0.42, "sfx":0.85}, "state":"menu",
		"flight":{"throttle":0.36, "engine":1, "speed":170, "boost":false, "stall":false, "pos":Vector3.ZERO},
		"mission":{"id":0}, "combat":{"incoming":false,"locked":false}, "camera_mode":0,
		"squad":{"units":[{"team":0, "pos":Vector3(1700, 0, 0)}]}}
	sound.setup(g)
	sound.tick(0.01)
	assert(sound.players.size() == 16)
	for key in sound.BEDS:
		assert(sound.players[key].playing)
		assert(sound.players[key].stream.loop_mode == AudioStreamWAV.LOOP_FORWARD)
	assert(sound.players.horizon.stream.get_length() == sound.players.pursuit.stream.get_length())
	assert(sound.players.engine.volume_db <= -79.9)
	g.state = "playing"
	g.camera_mode = 1
	for frame in 120: sound.tick(1.0 / 60.0)
	var cruise = sound.players.engine.pitch_scale
	assert(sound.players.cockpit.volume_db > -60)
	assert(sound.players.pursuit.volume_db > -60)
	g.flight.throttle = 1.0
	g.flight.boost = true
	g.combat.incoming = true
	g.combat.locked = true
	for frame in 60: sound.tick(1.0 / 60.0)
	assert(sound.players.engine.pitch_scale > cruise)
	assert(sound.intensity > 0.9)
	assert(sound.players.exhaust.volume_db > -60)
	assert(sound.players.alarm.playing)
	assert(sound.players.lock.playing)
	for key in sound.GAIN:
		sound.play_event(key)
		assert(sound.players[key].playing)
	var capture = AudioEffectCapture.new()
	capture.buffer_length = 0.45
	var master_bus = AudioServer.get_bus_index("Master")
	assert(master_bus >= 0)
	AudioServer.add_bus_effect(master_bus, capture)
	await wait_for_samples(capture)
	var rendered_frames = capture.get_frames_available()
	var rendered = capture.get_buffer(rendered_frames)
	var rendered_peak = 0.0
	for frame in rendered:
		rendered_peak = maxf(rendered_peak, maxf(absf(frame.x), absf(frame.y)))
	assert(rendered_frames > 0, "Godot audio mixer should render output frames")
	assert(rendered_peak > 0.001, "Synthesized tracks should reach the audio mixer")
	print("Captured audio output peak = ", snappedf(rendered_peak, 0.001), ", frames = ", rendered_frames)
	g.settings.master = 0
	sound.set_volume()
	for player in sound.players.values(): assert(player.volume_db <= -79.9)
	# Let the mixer finish its gain ramp, then sample the muted output separately.
	capture.clear_buffer()
	await wait_for_samples(capture)
	capture.clear_buffer()
	await wait_for_samples(capture)
	var silent_frames = capture.get_frames_available()
	assert(silent_frames > 0)
	for frame in capture.get_buffer(silent_frames):
		assert(absf(frame.x) < 0.003 and absf(frame.y) < 0.003)
	AudioServer.remove_bus_effect(master_bus, AudioServer.get_bus_effect_count(master_bus) - 1)
	g.settings.master = 1
	g.state = "pause"
	sound.tick(0.01)
	assert(sound.players.engine.volume_db <= -79.9)
	assert(sound.players.horizon.volume_db > -60)
	g.state = "menu"
	sound.reset_music()
	assert(sound.intensity == 0.0 and sound.players.pursuit.volume_db <= -79.9)
	print("Audio OK. 16 resources, 6 loops, synchronized lengths, cues, dynamic mix, pause and mute.")
	sound.queue_free()
	await create_timer(0.2).timeout
	quit()

