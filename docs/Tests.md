# Skybreak Windows validation

Tested December 22, 2026 on one Windows x64 PC with an NVIDIA GeForce GTX 1650, Godot 4.8 stable Standard (6b1d9928d), Forward+ and Vulkan. The Python tracker used 64-bit CPython 3.13.1. Automated tracker tests loaded the local MediaPipe model on a dark frame. No live webcam or physical controller was used. This report covers the 1.2.1 source and export.

[Menu screenshot](Skybreak.png) · [Flight screenshot](Flight.png) · [Tracker demonstration](TrackerDemo.png) · [Setup and controls](../README.md)

## Checks on the current revision

| Area | Result |
|---|---|
| Gesture and UDP contract | 11 Python tests passed, including model inference on a dark frame, calibration, smoothing, mapping and UDP behavior. |
| Flight model | 42 checks passed for trim, roll and pitch directions, G limits, assist, stalls, recovery, bank retention, turn time, pitch-up, takeoff, landing and impact. |
| Keyboard, mouse and gamepad settings | 20 input checks passed for response shaping, left-stick pitch direction, default and customized bindings, shortcut matching, JSON round-trip, partial settings recovery and wingman binding defaults. Physical gamepad feel remains untested. |
| Wingman orders | 6 checks passed for attack and cover orders, keyboard and gamepad shortcuts, and safe feedback when no wingman is available. Protected mission units are unaffected. |
| First-run graphics preset | 8 checks passed for discrete, integrated, unknown and software adapters, processor/memory thresholds and live adapter detection. The heuristic uses system memory and adapter type without reading dedicated GPU memory, so it is a starting point rather than a benchmark. |
| Profile and save recovery | Profile and save-store checks passed for purchases, upgrades, progression, versioned saves, previous-good backups and recovery from corrupt or unsupported files. Clean-PC and long-session recovery remain untested. |
| Mission logic | 331 assertions passed for objectives, success, failure, timers, waves, markers, roles, subtitle-backed radio cues, boss damage feedback, player-dependent escort and defense outcomes, relay payload handling, the 18-gate course, and deterministic checkpoint reconstruction. Failed-sortie retries restore the escort midpoint, relay drop zone, identified intercept contacts, next defense wave, course position or carrier phase. Actor damage, payload count and exact aircraft position are not serialized. The 5–10 minute target has not been timed in human playtests. |
| Campaign progression | Campaign persistence checks passed for sequential unlocks, failed-sortie stage retention across save/load and retry, explicit fresh restart, story-link flags, mission and stage checkpoints, save restoration and completion clamping. Live aircraft, enemies and scene nodes are intentionally excluded from saves. |
| Fleet and combat | Fleet geometry and animation checks passed. Combat and effects checks passed. |
| Audio | 16 resources and six loops passed synchronized lengths, cues, dynamic mix, pause and mute checks. |
| Integrated smoke | 258 checks passed with 0 failures, including the migrated page flow, full/minimal/off HUD paths and binding capture/cancellation regressions. The full verifier completed cleanly after the native UI and HUD control migrations. |
| Native UI controls | 425 assertions passed across the menu, campaign, briefing, settings, credits, help and binding pages at offscreen 1280 × 720, 1600 × 1000, 2560 × 1080 and 3840 × 2160 viewports. The test checks page flow, focus, visible action bounds, active device prompts, UI scale and locked missions. The verified hub-page teardown fix leaves no leaked Button, CanvasItem, ObjectDB, texture or font diagnostics. |
| Native HUD controls | 127 assertions passed across full, minimal and off HUD modes at 1280 × 720, 1600 × 900, 1600 × 1000, 2560 × 1080 and 3840 × 2160 viewports. The test checks responsive bounds, objective visibility, map and mission-board overlays, native text/card layout, and device-aware keyboard/gamepad prompts. |
| Aircraft damage and exhaust haze | 3,405 airframe-damage assertions passed across all 10 fleet variants, including clamping, reset, per-aircraft material isolation and production player/squad updates. Fleet checks passed for per-exhaust haze, idle threshold, throttle response, boost strength and bounded geometry. A rendered fleet photo was checked on the GTX 1650. Damage is scorch and chipped-paint shading, without structural deformation. |
| First-visible effect timing | An isolated probe of existing combat effects on the GTX 1650 found no repeatable first-use-specific hitch, but frame-time outliers made the measurements noisy. The new exhaust haze was not separately timed on a cold shader cache. One early probe may have cleared Skybreak's per-user shader cache due to a disposable-profile path mistake. The OS and GPU-driver caches were not cleared. Later probes used a verified isolated app-data path. |
| Flight School | 18 exercises completed using synthetic keyboard input and the production mouse-aim mapping. Centered and out-of-bounds cursor positions were checked. The rendered run simulated 258 measured frames, with 16.676 ms median and 49.428 ms p95 frame time. Physical cursor behavior still needs hands-on review. |
| Rendered short soak | A 47-second run passed 22 checks with 0 failures, one isolated save probe, finite flight/camera transforms and stable object/memory readings. Memory peaked at 148.5 MiB and objects at 2,715. The previous camera-interpolation warning did not recur after camera updates moved to the physics loop. |
| One-hour soak | A 3,600-second real-time flight and mission run passed 1,697 checks and 60 isolated save probes with 0 failures. Recorded memory samples were 141.8 MiB initially, 150.8 MiB peak and 150.1 MiB at completion. Object samples were 2,548 initially, 2,893 peak and 2,852 at completion. This soak preceded the final native HUD-control migration, which has separate responsive and UI tests. |
| Tracker-to-game loopback | Each of two full-suite runs passed 364 synthetic UDP samples. Median accepted packet age ranged from 5 to 12 ms and p95 from 9 to 17 ms. Preview, bank motion, assist and recovery passed. |
| Windows export and packaging | The checked Godot editor and release template imported and exported the project. Skybreak.exe opened the menu, entered Glass Harbor, ran flight, paused, resumed and exited successfully. The release self-test simulates 0.7 flight seconds. The regenerated portable ZIP contains 203 verified files. The per-user installer passed silent installation, installed self-test and silent uninstall cleanup. The checksums are in the release assets. |
| Responsive UI capture | Native pages and Flight School were inspected at 1280 by 720 and 1600 by 1000. Requested 2560 by 1080 and 3840 by 2160 launches were constrained by the attached display to 1924 by 1055, where menu, campaign and full HUD remained readable. |

The release export self-test completed 0.7 simulated flight seconds in the latest run. These checks ran on this development PC. They do not demonstrate first-use behavior on a clean PC, live camera timing, real controller response or long-session stability.

## Frame-time sample

The current 720p benchmark used a visible window, GTX 1650, sunset opening flight, clear weather, a disabled frame cap and disabled VSync. Each preset warmed for 180 frames and sampled 300 frames. A single run varied sharply between presets, so these readings are recorded as diagnostic output and do not support a performance target claim.

| Quality | 3D scale | FPS | Median ms | P95 ms |
|---|---:|---:|---:|---:|
| High | 90% | 134.3 | 7.326 | 9.830 |
| Medium | 74% | 94.6 | 10.396 | 14.812 |
| Low | 56% | 80.4 | 10.669 | 17.575 |
| Ultra | 100% | 85.6 | 10.727 | 14.316 |

The non-monotonic readings indicate substantial variation during this sample. Repeat across several clean runs before using it to estimate capacity or system requirements. Shader compilation, effects, larger battles and background activity can add frame time. The normal frame cap is 60 FPS.

On first launch, a discrete adapter with at least four processor cores and 8 GiB of system memory starts at High. Other discrete adapters start at Medium. Integrated adapters start at Medium only with at least six cores and 16 GiB of system memory. Unknown adapters start at Medium only with at least eight cores and 16 GiB. CPU rendering and other integrated systems start at Low. The saved preset can be changed in Settings. Dedicated graphics memory is not queried, and the heuristic has not been checked on a clean Windows PC.

## 1080p performance sample

Three visible-window runs used the GTX 1650, Godot 4.8 Vulkan, FSR 2, disabled VSync and frame cap, a 1920 by 1055 drawable area, clear-weather opening flight, 180 warm-up frames and 300 measured frames per preset. High quality used 90% render scale. The repeated High samples measured 102.3, 102.8 and 102.9 FPS, with median frame times of 9.800, 9.766 and 9.793 ms and p95 values of 11.528, 10.747 and 10.748 ms. Other preset FPS samples were Medium 127.7 to 130.4, Low 173.0 to 199.4, and Ultra 84.6 to 88.2.

A separate short High-preset stress check added eight hostile aircraft and emitted explosions and flares during 300 measured frames after 180 warm-up frames. It measured 98.7 FPS, 10.352 ms median and 12.897 ms p95. This supports the 60 FPS target for these short scenarios on the tested GTX 1650. The stress harness was temporary and is not retained in the repository, so this specific result is not directly reproducible from the current checkout. None of these samples establishes performance on weaker hardware or during long, weather-heavy sessions.

## Reproduction

From the extracted project folder, close other game and tracker instances first. Run each command separately in PowerShell.

    powershell -NoProfile -ExecutionPolicy Bypass -File tools/setup_tracker.ps1
    powershell -NoProfile -ExecutionPolicy Bypass -File tools/build.ps1 -Check
    powershell -NoProfile -ExecutionPolicy Bypass -File tools/verify.ps1 -Graphics
    ./.tools/godot.exe --path game --resolution 1920x1080 --audio-driver Dummy --script res://tests/benchmark.gd
    ./.tools/godot.exe --path game --audio-driver Dummy --script res://tests/visual.gd
    ./.tools/godot.exe --path game --resolution 1280x720 --audio-driver Dummy --log-file user://soak.log --script res://tests/soak.gd

The benchmark and soak windows are visible. The benchmark warms for 180 frames and measures 300 frames per quality preset. The soak runs for one hour by default, logs memory/object samples every 10 seconds, exercises a scene restart every 45 seconds and checks an isolated save probe every minute. For a shorter validation run, append `-- --seconds=47`. Test logs are under .tools or in Godot user data as specified. Export captures and export-test.log go in %APPDATA%/Godot/app_userdata/Skybreak. See the milestone checklist in docs/04-Milestones.md for manual play checks.

## Limits and remaining checks

- Synthetic landmarks verify the tracker-to-game path. Exposure, camera buffering, live inference, display scanout and perceived response are outside the timing measurement. F3 reports the age of the latest accepted tracker-frame timestamp. Verifying end-to-end response under 80 ms requires a camera and display timing test.
- A physical gamepad, live hand tracking in varied lighting, installed English speech and a second-PC installation remain unverified.
- Exact 21:9 and 4K display review and a 5-to-10-player playtest remain incomplete. Campaign balance still needs human review across the full linked sequence.
- The visuals use original polygonal aircraft, procedural scenery, moving cloud layers and a vector cockpit. Buildings and trees are decorative. Collision follows terrain and water. The flight model is designed for a game and is not a training simulator.
- The user chose all-rights-reserved terms for project-created source and creative work. Public source access does not grant reuse permission. Third-party components retain their separate terms. Commercial release remains subject to unresolved name clearance, hardware and human testing, and storefront preparation.
