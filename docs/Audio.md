# Audio • offline original sound system

The audio system uses 16 original WAV resources, generated locally from oscillators, shaped waveforms and synthesized filtered noise. No remote audio assets, recordings, AI voice services or external runtime plugins are used. The bundled WAV files in `game/audio/` are the playable source of truth. Regenerate all assets from the reproducible Python and NumPy synthesizer `tools/audio.py` with `./.venv/Scripts/python.exe tools/audio.py`. The Music and SFX settings are linear levels. The engine applies them along with the quieter mix values in `game/core/sound.gd`. Default main-bus level 74%, music 47% and effects 84% work with conservative per-track gains. Set either music or effects to zero for mute.

| File | Purpose |
|---|---|
| `horizon.wav` | 34-second stereo, slow D-minor / F-major score for menus and flight. Warm, wide layered pads and muted bell tones. |
| `pursuit.wav` | Matching 34-second, phase-synchronized pulse, hand-shaped rhythm, low drums and ticks, blended gradually into the primary theme during combat. |
| `engine.wav` | 5-second loop with layered turbine harmonics, filtered low-frequency exhaust and airy broadband pressure. Pitch follows thrust. |
| `wind.wav` | 5-second stereo filtered noise with slight turbulence. Pitch and gain follow airspeed. |
| `cockpit.wav` | 5-second low cockpit ambience with soft avionics resonance. Mix fades with cockpit camera. |
| `exhaust.wav` | 5-second wideband low-frequency exhaust thrum. Mix rises slightly at full throttle and distinctly during boost. |
| `gun.wav` | Short, dry layered gun snap and descending mechanical report. |
| `launch.wav` | 1.35-second low burst and descending filtered rocket ignition. |
| `burst.wav` | 2.6-second explosion, sub-frequency impact, broad debris and short tail. |
| `flare.wav` | 0.8-second hiss and descending flare chirp. |
| `lock.wav` | 0.23-second high registration cue for target lock. |
| `alarm.wav` | 0.54-second two-note repeating pulse for stalls or incoming threats. |
| `radio.wav` | 0.46-second short carrier and static sweep beneath spoken radio calls. |
| `click.wav` | 0.1-second interface click. |
| `win.wav` | 2.6-second resolving D-minor-style close-voiced reward chord. |
| `fail.wav` | 2.6-second descending low-register warning chord. |

The `game/core/sound.gd` node creates the players and begins the paired music beds at setup. It updates flight pitch, speed, cockpit and boost levels each rendered frame. It dampens the pursuit stem into the menu and returns to it on flight. Lock, alarm, radio, engine, action-event and one-shot helpers all check loaded resource availability and saved global/audio levels. Short cues use a small per-event time gate. Calls go to `play_event(key)` for gun, launch, burst, flare, lock, alarm, radio, click, win or fail. Do not call mission rewards from audio. The game owns mission state.

The `radio` event selects an authored English briefing based on `game.mission.id`, followed by several original periodic wingman and control calls. Windows voices are supplied by the operating system. Radio text is sent locally to Windows TTS only if an installed English voice exists, the project TTS setting is enabled, and sound is audible. Otherwise, the local synthetic radio cue continues without voice. No speech service or connection is required. Voice stops on pause or mute. The project has `audio/general/text_to_speech=true` enabled and users may disable it in project settings or by turning down SFX. Build and export Windows TTS behavior needs verification on the target user's Windows voice installations.

## Validation

`./.tools/godot_console.exe --headless --path game --script res://audio/test_audio.gd` exercises the resources on an in-memory mock game. It checks six synchronized loops, looping mode, flight activity, combat blend and alert, event triggers, engine changes under power, boost effects, pause and mute. Run `./.venv/Scripts/python.exe tools/audio.py` to rebuild the files, then rerun the test. It captures nonzero frames from the Godot mixer and verifies silence after mute. It does not verify audible quality on speakers or headset, an actual hardware audio driver, speech availability, or subjective tonal comfort. Please use comfortable listening volume, particularly for headphones.

