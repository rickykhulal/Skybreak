# Skybreak • 01 • Architecture

## Engine decision in five lines

1. Godot 4.8 stable Standard x86_64 lets the Windows client ship with a native runtime and embedded data.
2. PacketPeerUDP accepts loopback datagrams directly, avoiding a bridge process.
3. GDScript and text scenes make every screen, test and world reproducible without hand assembly.
4. Forward+ supports cascaded shadows, HDR, glow and atmospheric lighting on the target GPU.
5. Headless execution makes math, mission and integration regressions testable without a webcam.

## Runtime and files

| Root | Ownership and role |
|---|---|
| gesture/ | WP1 Python camera, landmark tracker, gesture interpretation, preview, local configuration and tests |
| game/project.godot, game/main.tscn, game/main.gd | WP2 composition, lifecycle, cameras and keyboard shortcuts |
| game/core/ | WP2 input and settings, WP3 flight integrator, WP6 combat and effects, WP7 AI, WP9 sorties and pilot profile, WP10 mixer |
| game/art/ | WP4 flight models, surfaces, animation and fallback geometry |
| game/world/ | WP5 terrain, landmarks, ocean, sky, weather and environmental lighting |
| game/ui/ | WP8 menu screens, instrument overlay and live preview, WP11 postprocessing |
| game/data/ | gameplay and presentation defaults |
| game/tests/, tools/, build/, docs/ | verification, deterministic generators and packaging, Windows release, handoff |

## Data flow

    Webcam → latest mirrored RGB → MediaPipe VIDEO → one or two sets of 21 landmarks
        ├─ pose + neutral reference → smooth, apply dead zones → UDP 5005 → input merge
        └─ skeleton and status → debug window + optional JPEG → UDP 5006 → preview texture
    Recalibration from settings → UDP 5007 → tracker
    Keyboard + pad + freshest valid controls → 60 Hz flight → AI → combat → mission rules
        ├─ state snapshot → camera, airframes, world, HUD, sound
        └─ debrief → local pilot profile + arena records

## UDP v1 and configuration schema

Loopback IPv4 only. Control is a UTF-8 JSON object at 30–60 Hz. Example during active tracking

    {"v":1,"seq":45,"t_ms":1797240000123,"status":"tracking","cal":1.0,"gesture":"pinch","confidence":0.94,"roll":0.1,"pitch":0.2,"yaw":-0.1,"throttle":0.0,"actions":["gun"],"light":true}

seq increases per session. t_ms is capture time on the PC epoch clock. cal and confidence are 0–1, four axes are −1 to +1, positive right / nose up / right / accelerate. Status is tracking, calibrating, missing, lost, no_camera or error. Actions are level states gun, missile, gear, boost, flare, lock, prev, next. Edge detection belongs to the client. JPEG is a single datagram below 60 KiB. Send ASCII CALIBRATE to 5007. No recording or off-device camera traffic.

- gesture/config.json holds camera, frequency, neutral duration, thresholds, ports, smoothing, scales and bindings.
- game/data/tuning.json holds flight, combat, AI and mission parameters as named numbers or arrays. SI units unless marked degrees or ratios.
- user://settings.json holds quality, scale, frame cap, effects, weather, time, sound, gains and preview preferences. user://pilot.json holds XP, credits, selected and owned airframes, upgrades, campaign results and best runs. Read defaults for absent keys.

## Risks and mitigations

| Risk | Response and check |
|---|---|
| Stale actions | Discard old frames, time-stamp acquisition, bound queues and release on loss. Distinguish capture to physics from exposure and display delay. |
| Pose overlap or drift | Neutral sampling, scaled landmarks, configurable mapping and reset. Test each hand. |
| Webcam absent, port occupied, dark scene | Keep keyboard available from boot. Surface state and light warning. Engage recovery only after actual tracking. |
| GPU pressure | Batch scenery, simplify distant geometry, expose render scale and effects. Measure after warmup. |
| Terrain collisions and fast objects | Sample the visible height function and sweep projectiles. Test low passes. |
| Missing or restricted media | Original assets and documented open licenses, offline fallback, attribution and rebuild paths. |
| Scope | Verify the playable loop first. Identify untested hardware paths. A small original production cannot guarantee AAA art or hardware coverage. |
