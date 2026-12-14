# Skybreak 1.0 • Windows validation

Tested December 14, 2026 on one Windows x64 PC with an NVIDIA GeForce GTX 1650, Godot 4.8 stable Standard (6b1d9928d), Forward+ and Vulkan. The local tracker used 64-bit CPython 3.13.1. A project-local Python 3.13.17 installation was also exercised in a separate test directory.

[Main menu captured from the EXE](Skybreak.png) · [Campaign flight captured from the EXE](Flight.png) · [Tracker demonstration with simulated hand](TrackerDemo.png) · [Setup and controls](../README.md)

## What passed

| Milestone | Checks | Observed result |
|---|---|---|
| M1 | Python classifier, calibration, smoothing, mapping and UDP | 11 tests passed, including loading the real MediaPipe model on a dark frame. |
| M1 | Flight integrator | All 24 checks passed across Arcade, Normal and Realistic. These cover trim, direction, G limits, assist, stalls, recovery, landing and impact. |
| M1 | Python demo → local UDP → Godot physics and plane | 337 unique tracking packets in the final run. Median packet age was 11 ms and the 95th percentile was 23 ms. A second run gave 9 and 21 ms respectively. The jet banked, JPEG preview arrived, tracking was lost, assist activated and tracking resumed. |
| M2 | Terrain and fleet | Runway 18 m, base 35 m, collision and height data shared. Nine named models and the Scout fallback passed geometry and animation checks. |
| M3 | In-game combat and effects | The pooled objects, target changes, hit handling, countermeasures and reset checks passed. Reviewed chase, cockpit, contact, target and map captures. |
| M4 | Mission states | 112 assertions passed for objective, success, failure, timers, waves, markers, roles, training and restart. Some test outcomes are scripted directly. |
| M4 | Full Flight School | Engine key events completed all 17 exercises with 425 points, both headless and rendered. |
| M4 | Profile and audio | Save and reload, purchases, upgrade, rank, replay, free flight, sorted top-five scores and zero-score arena exit passed. The mixer suite checked 16 clips, six loops, gains, music transitions, pause and mute. |
| M5 | Integrated scenes | 253 checks passed in headless mode and again in Vulkan. These include all nine mode entrances, help, pause, resume, four cameras, map, scoreboard, restart, returning home, ending free flight and arena, simultaneous keyboard and hand input, expired packets, four quality levels × five weather settings × five lighting options. |
| M5 | Missing files | A separate headless source copy with audio, fonts, both panoramas and both PNGs absent reached campaign flight. Expected warnings appeared. Original game files remained intact. |
| M5 | Windows release | Godot imported and exported the release. The embedded-data EXE opened the menu, entered Glass Harbor, simulated flight, paused, resumed, wrote both captures and exited with code zero. A second run with the simulated tracker displayed the skeleton in the preview and changed the bank angle and pose label. No live camera was used. |

## Frame times

The benchmark launched the first campaign flight at sunset, in clear weather. It warmed each preset for 72 rendered frames and measured the following 210 frames with the cap and VSync off, dummy audio, and no tracker. Values are elapsed wall time between frames. The 720p window and 1080p fullscreen view have the listed output sizes. The HUD stays at output resolution while the preset scales the 3D view.

| Quality | 3D scale | 720p FPS | 720p median / p95 ms | 1080p FPS | 1080p median / p95 ms |
|---|---:|---:|---:|---:|---:|
| Low | 56% | 208.1 | 4.72 / 6.29 | 154.1 | 6.29 / 8.83 |
| Medium | 74% | 162.1 | 6.07 / 8.36 | 118.1 | 8.46 / 11.53 |
| High | 90% | 140.6 | 7.11 / 8.48 | 93.5 | 10.68 / 12.24 |
| Ultra | 100% | 134.5 | 7.42 / 8.82 | 80.7 | 12.46 / 14.05 |

This is a short sample of the opening scene. Frame rates can fall during first use, shader compilation, effects, capture, background activity or larger battles. A screenshot sequence that read back and encoded frames while changing scenes showed substantial stalls. The normal frame cap is 60 FPS.

## Reproduction

From the extracted root follow the [tools setup](../README.md#run-and-build-from-source). Close the game and tracker first to free the three loopback ports. Run each command separately in PowerShell.

    powershell -NoProfile -ExecutionPolicy Bypass -File tools/setup_tracker.ps1
    powershell -NoProfile -ExecutionPolicy Bypass -File tools/build.ps1 -Check
    powershell -NoProfile -ExecutionPolicy Bypass -File tools/verify.ps1 -Graphics
    ./.tools/godot_console.exe --path game --resolution 1280x720 --audio-driver Dummy --script res://tests/benchmark.gd
    ./.tools/godot_console.exe --path game --fullscreen --audio-driver Dummy --script res://tests/benchmark.gd
    ./.tools/godot_console.exe --path game --audio-driver Dummy --script res://tests/visual.gd

Fullscreen follows the active monitor. Read the viewport size in the log. Test logs are under .tools. Screenshots and export-test.log go in %APPDATA%/Godot/app_userdata/Skybreak. See [the milestone checklist](04-Milestones.md) for manual play checks.

## Limits and remaining hardware checks

- Simulated landmarks verify the tracker-to-game path. Exposure, camera buffering, real hand inference, display scanout and perceived response are outside that timing. F3 measures the latest accepted frame timestamp to physics. Verifying the 80 ms end-to-end target requires an actual camera and display timing test.
- Physical hand tracking in varied light, an actual gamepad, installed English speech and a second PC remain unverified. The game has been tested through automated objectives and input paths. Human campaign balance and long-session performance remain open playtesting questions.
- The visuals use original polygonal aircraft, procedural scenery, moving cloud layers, a drawn cockpit and a screen-space motion effect. Buildings and trees are decorative. Collision follows terrain and water. The flight model is designed for a game. The production scope is smaller than a commercial AAA simulator.
