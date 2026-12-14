# Skybreak • 02 • Parallel work packages

Each section is a separate handoff. Supply its recipient with the workspace and shared contract.

## WP1 • Hands

Build the OpenCV + MediaPipe camera process and debug view. Mirror images, calibrate for three stable seconds, filter pose and motion, support both hands and provide preview and recalibration.

Read docs/03-Contract.md. Work only on the listed outputs. Use snake_case paths, methods and fields, Godot 4.8 Standard and Python 3.13 on Windows. +Y up, forward −Z. Controls are roll right, pitch up, yaw right and throttle rate in [−1,1]. UDP 127.0.0.1:5005 carries UTF-8 JSON v=1, seq, t_ms, status, cal, gesture, confidence, light, the four axes and actions[] (gun, missile, gear, boost, flare, lock, prev, next). Only tracking is actionable. Port 5006 carries JPEG. Port 5007 accepts CALIBRATE.

- Inputs include camera index, model and configurable gesture mappings.
- Deliver requirements.txt, gesture/config.json, gesture/server.py, gesture/controls.py, gesture/test_controls.py, gesture/hand_landmarker.task.
- Expose python gesture/server.py and python -m unittest discover -s gesture.
- Acceptance tests — Test neutral drift, five poses, scale, swipe, missing vs lost and reacquisition. Verify no-camera and UDP operation.
- Done when all owned files are present, interfaces match, and runnable checks and any hardware limitations are recorded. Provide complete source with paths and send integration notes for the release owner.

## WP2 • Client

Create a runnable Godot scene and coordinate module lifetimes, cameras, pause and device merging.

Read docs/03-Contract.md. Work only on the listed outputs. Use snake_case paths, methods and fields, Godot 4.8 Standard and Python 3.13 on Windows. +Y up, forward −Z. Controls are roll right, pitch up, yaw right and throttle rate in [−1,1]. UDP 127.0.0.1:5005 carries UTF-8 JSON v=1, seq, t_ms, status, cal, gesture, confidence, light, the four axes and actions[] (gun, missile, gear, boost, flare, lock, prev, next). Only tracking is actionable. Port 5006 carries JPEG. Port 5007 accepts CALIBRATE.

- Inputs include packet, keyboard, gamepad, per-user overrides.
- Deliver game/project.godot, game/main.tscn, game/main.gd, game/core/input.gd, game/data/tuning.json.
- Expose input.poll() returns a Dictionary, main.start(id) and main.finish(won,reason) change mode.
- Acceptance tests — Boot without camera. Override one axis while holding another gesture. Kill sender, ensure held actions clear and level assist is cancellable.
- Done when all owned files are present, interfaces match, and runnable checks and any hardware limitations are recorded. Provide complete source with paths and send integration notes for the release owner.

## WP3 • Flight

Integrate arcade-assisted lift, angle of attack, gravity, thrust, drag, stalls, bank and component damage with three difficulty settings.

Read docs/03-Contract.md. Work only on the listed outputs. Use snake_case paths, methods and fields, Godot 4.8 Standard and Python 3.13 on Windows. +Y up, forward −Z. Controls are roll right, pitch up, yaw right and throttle rate in [−1,1]. UDP 127.0.0.1:5005 carries UTF-8 JSON v=1, seq, t_ms, status, cal, gesture, confidence, light, the four axes and actions[] (gun, missile, gear, boost, flare, lock, prev, next). Only tracking is actionable. Port 5006 carries JPEG. Port 5007 accepts CALIBRATE.

- Inputs include SI controls, tuning, terrain altitude.
- Deliver game/core/flight.gd, game/tests/flight_test.gd.
- Expose reset() and step(dt, controls, ground) on a RefCounted flight state.
- Acceptance tests — Verify trim, stall recovery, directional signs, bounded G, gear landing, crash and equivalent runs at fixed tick.
- Done when all owned files are present, interfaces match, and runnable checks and any hardware limitations are recorded. Provide complete source with paths and send integration notes for the release owner.

## WP4 • Art

Supply detailed original or openly licensed custom meshes and materials, animation pivots, visual variants, fallback, LOD and provenance.

Read docs/03-Contract.md. Work only on the listed outputs. Use snake_case paths, methods and fields, Godot 4.8 Standard and Python 3.13 on Windows. +Y up, forward −Z. Controls are roll right, pitch up, yaw right and throttle rate in [−1,1]. UDP 127.0.0.1:5005 carries UTF-8 JSON v=1, seq, t_ms, status, cal, gesture, confidence, light, the four axes and actions[] (gun, missile, gear, boost, flare, lock, prev, next). Only tracking is actionable. Port 5006 carries JPEG. Port 5007 accepts CALIBRATE.

- Inputs include fictional aircraft types and faction colours.
- Deliver game/art/fleet.gd, docs/Assets.md.
- Expose make(kind,team) returns Node3D and animate(model,dt,controls,gear,power) updates it.
- Acceptance tests — Inspect nine distinct types, moving parts, normals, gear and rotor. Check unknown type and verify attribution.
- Done when all owned files are present, interfaces match, and runnable checks and any hardware limitations are recorded. Provide complete source with paths and send integration notes for the release owner.

## WP5 • Archipelago

Build mountain islands, water, river, trees, settlements and bases with sky and weather.

Read docs/03-Contract.md. Work only on the listed outputs. Use snake_case paths, methods and fields, Godot 4.8 Standard and Python 3.13 on Windows. +Y up, forward −Z. Controls are roll right, pitch up, yaw right and throttle rate in [−1,1]. UDP 127.0.0.1:5005 carries UTF-8 JSON v=1, seq, t_ms, status, cal, gesture, confidence, light, the four axes and actions[] (gun, missile, gear, boost, flare, lock, prev, next). Only tracking is actionable. Port 5006 carries JPEG. Port 5007 accepts CALIBRATE.

- Inputs include camera, time, graphics settings and coordinates.
- Deliver game/world/islands.gd, game/world/sea.gdshader, game/world/sky.gdshader.
- Expose height_at(x,z), setup(settings), configure(settings), tick(dt,camera) on Node3D.
- Acceptance tests — Inspect shore, stream, flat runway and hostile base. Compare collision samples. Cycle all weather and time combinations.
- Done when all owned files are present, interfaces match, and runnable checks and any hardware limitations are recorded. Provide complete source with paths and send integration notes for the release owner.

## WP6 • Combat

Implement fictional arcade scoring, pooled shots, lock progress, decoys, damage states and feedback effects.

Read docs/03-Contract.md. Work only on the listed outputs. Use snake_case paths, methods and fields, Godot 4.8 Standard and Python 3.13 on Windows. +Y up, forward −Z. Controls are roll right, pitch up, yaw right and throttle rate in [−1,1]. UDP 127.0.0.1:5005 carries UTF-8 JSON v=1, seq, t_ms, status, cal, gesture, confidence, light, the four axes and actions[] (gun, missile, gear, boost, flare, lock, prev, next). Only tracking is actionable. Port 5006 carries JPEG. Port 5007 accepts CALIBRATE.

- Inputs include flight state, contacts, controls, delta and targeting.
- Deliver game/core/combat.gd, game/core/effects.gd.
- Expose setup(game), reset(), tick(dt) and hit(target,amount) with game object references.
- Acceptance tests — Test sustained shots, lock acquisition, release, decoy, destruction, reset, bounded pool use and expiry.
- Done when all owned files are present, interfaces match, and runnable checks and any hardware limitations are recorded. Provide complete source with paths and send integration notes for the release owner.

## WP7 • Squadrons

Give allies, hostiles and objectives distinct behaviour. Manage target selection and contact metadata for the HUD.

Read docs/03-Contract.md. Work only on the listed outputs. Use snake_case paths, methods and fields, Godot 4.8 Standard and Python 3.13 on Windows. +Y up, forward −Z. Controls are roll right, pitch up, yaw right and throttle rate in [−1,1]. UDP 127.0.0.1:5005 carries UTF-8 JSON v=1, seq, t_ms, status, cal, gesture, confidence, light, the four axes and actions[] (gun, missile, gear, boost, flare, lock, prev, next). Only tracking is actionable. Port 5006 carries JPEG. Port 5007 accepts CALIBRATE.

- Inputs include mission roster, player, world height and elapsed time.
- Deliver game/core/squad.gd.
- Expose setup(game), spawn(kind,team,pos), tick(dt), cycle() and reset().
- Acceptance tests — Observe patrol, pursuit, firing, evasion, retreat, backup and three skill profiles. Verify removed targets cannot be selected.
- Done when all owned files are present, interfaces match, and runnable checks and any hardware limitations are recorded. Provide complete source with paths and send integration notes for the release owner.

## WP8 • Interface

Create polished scalable frontend, instruments, projected markers, arrows, horizon, radar, map, help, debug, preview drag and settings.

Read docs/03-Contract.md. Work only on the listed outputs. Use snake_case paths, methods and fields, Godot 4.8 Standard and Python 3.13 on Windows. +Y up, forward −Z. Controls are roll right, pitch up, yaw right and throttle rate in [−1,1]. UDP 127.0.0.1:5005 carries UTF-8 JSON v=1, seq, t_ms, status, cal, gesture, confidence, light, the four axes and actions[] (gun, missile, gear, boost, flare, lock, prev, next). Only tracking is actionable. Port 5006 carries JPEG. Port 5007 accepts CALIBRATE.

- Inputs include game, pilot, controls, mission, viewport and JPEG.
- Deliver game/ui/panel.gd, game/ui/hud.gd.
- Expose setup(game) and refresh() on a Control. Use main.start(id) for launch.
- Acceptance tests — Check all mode transitions, resizing, tracking and offline states, readable labels, lock lead and Tab, M, F1, F3.
- Done when all owned files are present, interfaces match, and runnable checks and any hardware limitations are recorded. Provide complete source with paths and send integration notes for the release owner.

## WP9 • Sorties

Author six campaign sorties, free flight, escalating arena, lesson sequence, pilot progression, equipment and save.

Read docs/03-Contract.md. Work only on the listed outputs. Use snake_case paths, methods and fields, Godot 4.8 Standard and Python 3.13 on Windows. +Y up, forward −Z. Controls are roll right, pitch up, yaw right and throttle rate in [−1,1]. UDP 127.0.0.1:5005 carries UTF-8 JSON v=1, seq, t_ms, status, cal, gesture, confidence, light, the four axes and actions[] (gun, missile, gear, boost, flare, lock, prev, next). Only tracking is actionable. Port 5006 carries JPEG. Port 5007 accepts CALIBRATE.

- Inputs include gameplay and debrief events, profile JSON.
- Deliver game/core/mission.gd, game/core/profile.gd.
- Expose setup(game), begin(id), tick(dt) and profile.reward(won,id,score).
- Acceptance tests — Exercise each objective and failure, earn and spend once, restore after restart and tolerate malformed save.
- Done when all owned files are present, interfaces match, and runnable checks and any hardware limitations are recorded. Provide complete source with paths and send integration notes for the release owner.

## WP10 • Sound

Provide original dynamic music, changing engine and wind, cockpit, radio, alerts and one-shots.

Read docs/03-Contract.md. Work only on the listed outputs. Use snake_case paths, methods and fields, Godot 4.8 Standard and Python 3.13 on Windows. +Y up, forward −Z. Controls are roll right, pitch up, yaw right and throttle rate in [−1,1]. UDP 127.0.0.1:5005 carries UTF-8 JSON v=1, seq, t_ms, status, cal, gesture, confidence, light, the four axes and actions[] (gun, missile, gear, boost, flare, lock, prev, next). Only tracking is actionable. Port 5006 carries JPEG. Port 5007 accepts CALIBRATE.

- Inputs include flight speed, throttle, camera, danger and events.
- Deliver game/core/sound.gd, tools/audio.py, game/audio/*.wav.
- Expose setup(game), tick(dt), play_event(key) on Node.
- Acceptance tests — Audition loops and transitions. Test mute, volume persistence, lock and release and several simultaneous cues.
- Done when all owned files are present, interfaces match, and runnable checks and any hardware limitations are recorded. Provide complete source with paths and send integration notes for the release owner.

## WP11 • Rendering

Implement presets, post effects, frame limits and quality controls. Profile scenery and effects.

Read docs/03-Contract.md. Work only on the listed outputs. Use snake_case paths, methods and fields, Godot 4.8 Standard and Python 3.13 on Windows. +Y up, forward −Z. Controls are roll right, pitch up, yaw right and throttle rate in [−1,1]. UDP 127.0.0.1:5005 carries UTF-8 JSON v=1, seq, t_ms, status, cal, gesture, confidence, light, the four axes and actions[] (gun, missile, gear, boost, flare, lock, prev, next). Only tracking is actionable. Port 5006 carries JPEG. Port 5007 accepts CALIBRATE.

- Inputs include camera, settings, boost, exposure, load factor and GPU.
- Deliver game/ui/post.gdshader, game/core/graphics.gd.
- Expose setup(game), apply(), tick(dt).
- Acceptance tests — Compare four presets, each effect off and on, and scale. Run a real GPU sample and identify its scope.
- Done when all owned files are present, interfaces match, and runnable checks and any hardware limitations are recorded. Provide complete source with paths and send integration notes for the release owner.

## WP12 • Release

Integrate and exercise the client and tracker. Export a reproducible Windows build with offline instructions and checks.

Read docs/03-Contract.md. Work only on the listed outputs. Use snake_case paths, methods and fields, Godot 4.8 Standard and Python 3.13 on Windows. +Y up, forward −Z. Controls are roll right, pitch up, yaw right and throttle rate in [−1,1]. UDP 127.0.0.1:5005 carries UTF-8 JSON v=1, seq, t_ms, status, cal, gesture, confidence, light, the four axes and actions[] (gun, missile, gear, boost, flare, lock, prev, next). Only tracking is actionable. Port 5006 carries JPEG. Port 5007 accepts CALIBRATE.

- Inputs include completed game and gesture directories, Godot 4.8 stable Standard and matching template.
- Deliver game/export_presets.cfg, game/tests/smoke.gd, tools/build.ps1, build/Skybreak.exe, README.md, docs/Tests.md.
- Expose powershell -ExecutionPolicy Bypass -File tools/build.ps1.
- Acceptance tests — Test clean launch, headless tests, campaign, restart, keyboard only, simulated UDP, preview and release launch. Record unverified hardware.
- Done when all owned files are present, interfaces match, and runnable checks and any hardware limitations are recorded. Provide complete source with paths and send integration notes for the release owner.
