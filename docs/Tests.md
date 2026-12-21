# Skybreak Windows validation

Tested December 21, 2026 on one Windows x64 PC with an NVIDIA GeForce GTX 1650, Godot 4.8 stable Standard (6b1d9928d), Forward+ and Vulkan. The Python tracker used 64-bit CPython 3.13.1. Automated tracker tests loaded the local MediaPipe model on a dark frame. No live webcam or physical controller was used.

[Menu screenshot](Skybreak.png) · [Flight screenshot](Flight.png) · [Tracker demonstration](TrackerDemo.png) · [Setup and controls](../README.md)

## Checks on the current revision

| Area | Result |
|---|---|
| Gesture and UDP contract | 11 Python tests passed, including model inference on a dark frame, calibration, smoothing, mapping and UDP behavior. |
| Flight model | 42 checks passed for trim, roll and pitch directions, G limits, assist, stalls, recovery, bank retention, turn time, pitch-up, takeoff, landing and impact. |
| Keyboard, mouse and gamepad settings | 14 input checks passed for response shaping, defaults and customized bindings, shortcut matching, JSON round-trip and partial settings recovery. Physical gamepad feel remains untested. |
| Profile and progression | Profile checks passed for purchases, upgrades, rank, rewards, arena scores and free-flight behavior. |
| Mission logic | 112 assertions passed for objectives, success, failure, timers, waves, markers, roles, training and restart. Some mission outcomes are scripted directly. |
| Fleet and combat | Fleet geometry and animation checks passed. Combat and effects checks passed. |
| Audio | 16 resources and six loops passed synchronized lengths, cues, dynamic mix, pause and mute checks. |
| Integrated scenes | 253 checks passed headless and again with Vulkan, including the main modes, help, pause, cameras, maps, scoreboard, restart, weather and graphics combinations. |
| Flight School | 17 exercises completed using synthetic keyboard events. The rendered run simulated 255 frames, with 16.8 ms median and 46.89 ms p95 frame time. |
| Tracker-to-game loopback | 346 synthetic UDP samples. Median accepted packet age was 10 ms and p95 was 29 ms. Preview, bank motion, assist and recovery passed. |
| Windows export | The checked Godot editor and release template imported and exported the project. Skybreak.exe opened the menu, entered Glass Harbor, ran flight, paused, resumed and exited successfully. The screenshot captures were inspected after export. |

The release export self-test completed about 1.93 simulated flight seconds. These checks ran on this development PC. They do not demonstrate first-use behavior on a clean PC, live camera timing, real controller response or long-session stability.

## Frame-time sample

The current 720p benchmark used a visible window, GTX 1650, sunset opening flight, clear weather, a disabled frame cap and disabled VSync. Each preset warmed for 180 frames and sampled 300 frames. A single run varied sharply between presets, so these readings are recorded as diagnostic output and do not support a performance target claim.

| Quality | 3D scale | FPS | Median ms | P95 ms |
|---|---:|---:|---:|---:|
| High | 90% | 134.3 | 7.326 | 9.830 |
| Medium | 74% | 94.6 | 10.396 | 14.812 |
| Low | 56% | 80.4 | 10.669 | 17.575 |
| Ultra | 100% | 85.6 | 10.727 | 14.316 |

The non-monotonic readings indicate substantial variation during this sample. Repeat across several clean runs before using it to estimate capacity or system requirements. Shader compilation, effects, larger battles and background activity can add frame time. The normal frame cap is 60 FPS.

## 1080p opening-flight sample

One visible-window run used the GTX 1650, FSR 2, an uncapped frame rate, disabled VSync and a 1920 × 1055 drawable area. The benchmark warmed for 180 frames and sampled 300 frames for each preset during the opening flight in clear weather. This sample did not include sustained combat, rain or storm effects. It records useful evidence for the 1080p target, but does not establish performance in representative combat and weather.

| Quality | 3D scale | FPS | Median ms | P95 ms |
|---|---:|---:|---:|---:|
| High | 90% | 95.2 | 9.511 | 10.975 |
| Medium | 74% | 131.8 | 7.537 | 8.958 |
| Low | 56% | 199.2 | 4.913 | 6.155 |
| Ultra | 100% | 89.4 | 11.152 | 13.325 |

## Reproduction

From the extracted project folder, close other game and tracker instances first. Run each command separately in PowerShell.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/setup_tracker.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tools/build.ps1 -Check
powershell -NoProfile -ExecutionPolicy Bypass -File tools/verify.ps1 -Graphics
./.tools/godot_console.exe --path game --resolution 1920x1080 --audio-driver Dummy --script res://tests/benchmark.gd
./.tools/godot.exe --path game --audio-driver Dummy --script res://tests/visual.gd
```

The benchmark window is visible. It warms for 180 frames and measures 300 frames per quality preset. Read the viewport size in the log. Test logs are under .tools. Export captures and export-test.log go in %APPDATA%/Godot/app_userdata/Skybreak. See [the milestone checklist](04-Milestones.md) for manual play checks.

## Limits and remaining checks

- Synthetic landmarks verify the tracker-to-game path. Exposure, camera buffering, live inference, display scanout and perceived response are outside the timing measurement. F3 reports the age of the latest accepted tracker-frame timestamp. Verifying end-to-end response under 80 ms requires a camera and display timing test.
- A physical gamepad, live hand tracking in varied lighting, installed English speech and a second-PC installation remain unverified.
- No one-hour soak or 5-to-10-player playtest has been completed. Campaign balance and save recovery over extended play need those checks.
- The visuals use original polygonal aircraft, procedural scenery, moving cloud layers and a vector cockpit. Buildings and trees are decorative. Collision follows terrain and water. The flight model is designed for a game and is not a training simulator.
- The original game source, artwork and music do not yet have a public redistribution licence. The user must choose those terms before a commercial release.
