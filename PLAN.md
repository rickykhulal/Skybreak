# Skybreak release quality plan

## Starting point

This plan improves the existing Godot 4.8 project. It keeps the Windows PC scope, the current UDP hand-control interface, and the current game project. No engine change or project restart is planned.

The baseline was clean at commit 80d4e0a on main. Work has since progressed through the phase branches to `release/phase-5-stability`. Skybreak 1.2.0 was published on the public repository. The 1.2.1 follow-up has been prepared and validated on this Windows PC.

### Baseline checks

I ran powershell -NoProfile -ExecutionPolicy Bypass -File tools/verify.ps1. The checked-in test suite passed after I repaired the missing Python 3.13 virtual-environment launcher using the Python 3.13 installation already on this PC. This changed ignored files under .venv/ only.

| Check | Baseline result |
|---|---|
| Gesture Python suite | 11 passed, including model inference on a dark frame and the UDP contract |
| Flight model | Passed, no failures |
| Pilot profile | Passed, no failures |
| Mission logic | 112 checks passed |
| Aircraft and combat | Fleet passed; combat and effects passed |
| Audio | 16 resources, 6 loops, synchronized lengths, cues, dynamic mix, pause and mute passed |
| Smoke | 253 checks passed |
| Flight School | 256 simulated frames, 16.663 ms median and 34.282 ms p95 |
| Tracker-to-game loopback | Passed with 364 packets, 8 ms median and 13 ms p95; preview, assist and recovery passed |

The suite does not export the Windows game or test it on another PC. Existing project documentation reports 93.5 FPS average at 1080p High on one GTX 1650. That is a previous measurement, not a fresh release benchmark.

## Current release status

The current work includes a more responsive flight model and input settings, procedural aircraft and scenery updates, native menu and campaign controls, player-dependent campaign stages with checkpoint retries, device-aware native HUD prompts, exhaust heat haze, health-driven scorch and chipped paint, a public-source rights notice, and Windows packaging. The menu, mission selection and interface captures have been reviewed. The project version is 1.2.1.

Commit `4c3e79b` remains published on `main` and `release/phase-5-stability`, with tag `v1.2.0`. The 1.2.1 changes passed the full integrated verifier on December 22, 2026. Native UI teardown passed 425 assertions without leak diagnostics, the native HUD test passed 127 assertions, and airframe damage passed 3,405 assertions. The one-hour flight/mission soak passed 1,697 checks and 60 isolated save probes. The regenerated 203-file portable ZIP and installer passed local package, install, self-test and uninstall checks. Exact results and test conditions are recorded in [docs/Tests.md](docs/Tests.md).

This remains a public Windows test release. Exhaust heat haze and health-driven scorch/chipped paint now render, but they do not deform aircraft geometry. The original plan's clean second-PC, physical-controller, live-camera, exact 16:10/21:9/4K, weaker-PC performance and 5-to-10-player playtest gates remain open. Human campaign clear times are unmeasured. These items are not inferred from automated or single-PC results.

The user authorized publishing the source and Windows downloads to the public GitHub repository. Project-created code and creative work are all rights reserved, with third-party terms preserved. Skybreak remains a working title.

## How work will proceed

- Complete one phase at a time on its own branch. Keep each phase launchable and playable. Make small commits that explain a single change.
- Keep current tests. Add regression coverage for changed behavior and preserve the gesture UDP contract. Never loosen a failing check to make a build pass.
- At the end of each phase, run the relevant automated suite, export and launch a Windows build, capture the real game, inspect the capture, and fix visible faults before reporting the phase.
- Report exact test and frame-rate results with machine, resolution, graphics preset and warm-up conditions. Label anything unmeasured.
- Keep a list of human checks. A clean-PC install, real controller feel, live webcam use and feedback from 5 to 10 players require additional hardware or human testing and cannot be inferred from simulation.
- The user approved public source and Windows download updates to the requested GitHub repository, selected Skybreak as the working title, and chose all-rights-reserved terms for project originals.

## Phase 1 — Flight feel and controls

**Branch:** release/phase-1-flight-feel. Begin with a reproducible flight regression suite. The current flight.gd auto-level condition depends on roll input alone, so it levels the wings while pitch is held. Normal difficulty also continuously levels a released large bank. Input uses one smoothing rate and hard-coded keyboard and gamepad bindings. The chase camera assigns its position directly each frame.

1. Add numerical flight checks for turn rate, bank retention while pulling, pitch-up, stall recovery, takeoff and landing. Record the conditions and thresholds in each test.
2. Fix the confirmed roll behavior, add gentle pitch centering on Arcade and Normal, and make the difficulty levels measurably different while retaining their G limits. A deterministic 45-degree bank should remain within 5 degrees for 2 seconds while pulling. On Normal, releasing a 45-degree bank should change it by no more than 5 degrees over 3 seconds, while a released 10-degree bank should settle to within 3 degrees of level over 5 seconds. At 190 m/s and a steady 45-degree bank, a 90-degree turn should take 6 to 10 seconds on Arcade, 8 to 13 seconds on Normal and 13 to 20 seconds on Realistic. These turn ranges follow the current model's difficulty multipliers. Measure and record pitch-up, stall recovery, takeoff and landing thresholds before changing their tuning.
3. Add separate keyboard rise and release response, then mouse-aim flight. Add full keyboard and gamepad rebinding, pitch inversion, sensitivity, dead zone and response curve settings. Keep hand input on the existing UDP ports and message format.
4. Add the damped chase camera with turn look, speed-based framing, adjustable FOV and shake. Enable physics interpolation, make VSync the default with a user setting to disable it, and add a tuning panel available only in debug builds.

**Done means** the specified bank tests pass; turning, pitch-up, stall recovery, takeoff and landing have documented numeric ranges; the three handling modes are distinct; keyboard, mouse and gamepad settings work and persist; existing gesture and mission tests pass; camera motion is damped; and an exported Windows build launches into a playable flight. Capture and inspect menu, chase and cockpit views before closing the phase.

## Phase 2 — Art direction and graphics

Write the required one-page art direction before asset changes. Define mood, palette, lighting, typography and target frames for the menu, chase combat and cockpit. Use it to improve the existing procedural aircraft and island art, or choose replacement glTF files only after checking commercial-use terms and recording source and licence in docs/Assets.md. Add panel and roughness detail, decals, animated surfaces, gear, afterburner, heat haze and damage. Build a usable 3D cockpit, terrain and airfield detail, reflective water and coastline foam, LODs, fly-through cloud layers, weather/time presets and readable effects. Tune shadows, ambient occlusion, antialiasing, bloom, color grade and optional motion effects together against the target frames.

**Done means** the three target frames match the written direction, aircraft and cockpit detail read clearly during flight, every new asset has compatible commercial-use terms documented, and representative captures have been inspected at 1080p. Measure the GTX 1650 target at 60 FPS at 1080p High when that hardware is available. Measure 1080p Low on a weaker documented PC when available. Do not claim either target from another PC's result.

## Phase 3 — Responsive UI and accessibility

Replace the fixed 1600 by 900 custom drawing in game/ui/ with Godot Control nodes and one shared Theme. Migrate in playable screen groups, keeping the current path available until its replacement works. Cover splash, main menu with a live hangar, mission selection and map, briefing, loadout, rotatable aircraft hangar, loading, pause, settings, debrief and credits. Provide working mouse, keyboard and gamepad navigation with visible focus and device-aware prompts.

Support 16:9, 16:10 and 21:9 from 1280 by 720 through 4K, plus an adjustable UI scale. Add full, minimal and off HUD modes; clear off-screen target and missile cues; subtitles; colorblind-safe team markers; reduced shake and flashing; remappable inputs; and separate volume controls. Keep transitions brief and nonblocking.

**Done means** each listed screen and game flow is operable from all three supported device types, focus remains visible, layout and text remain usable at all specified aspect ratios and resolutions, and input/accessibility settings persist. Capture the same screens across representative wide, standard and compact layouts and inspect them before the phase ends.

## Phase 4 — Training, campaign and feedback

Build on existing Flight School and the six campaign missions. Teach keyboard, mouse and gamepad first, and show gesture instructions only when hand input is enabled. Shape each sortie into a clear 5 to 10 minute sequence with objectives, checkpoints, radio dialogue with subtitles and explicit failure reasons. Make escort and defense results respond to player actions. Give enemy types distinct pursuit and evasion, add usable wingman commands, and make rewards, medals and best scores affect play. Keep the existing layered sound direction and improve warning and music timing alongside mission feedback.

**Done means** a first-time player can complete Flight School without the README, all six campaign missions can be completed from briefing to debrief with each supported control type, objective and failure feedback is understandable, saved rewards survive a restart, and automated mission/input/audio checks pass. Run documented play sessions and address serious findings before claiming the content is release-ready.

## Phase 5 — Stability and release preparation

Version save data, keep a recoverable backup, recover safely from missing or damaged settings and pilot files, and produce useful crash logs. Prewarm rendering paths where the test build demonstrates first-use hitches. Run a one-hour soak, verify portable ZIP and a clean Windows installer, and confirm the game works without Python or the Godot editor. Complete the icon, version, credits, asset notices and release disclosure. Prepare the store description, feature list, measured system requirements, actual-build screenshots, trailer shot list, itch.io preparation and Steam checklist.

Project-created source and creative work use the selected all-rights-reserved terms, with third-party terms preserved. Skybreak remains a working title. Store and trademark clearance remains necessary before commercial storefront submission. The user has explicitly approved public source and downloadable Windows release assets for the requested repository. Storefront publication remains outside this authorization.

**Done means** existing and new tests pass, the build exports and starts on a clean Windows PC, the one-hour soak completes without a crash or save loss, measured performance and limitations are stated accurately, package and notices are verified, and 5 to 10 human players have tested the game with serious issues addressed. Mark human or hardware gates incomplete until there is evidence.

## Known release gates

- Real gamepad responsiveness and remapping across devices.
- Physical hand-tracker use under varied lighting, with the existing UDP contract intact.
- Physical layout review on 16:10 and 21:9 displays and 4K. Offscreen bounds tests cover these viewport sizes, but do not replace display review.
- A clean-PC installation and first-launch check.
- GTX 1650 High and weaker-PC Low performance measurements, with actual hardware details.
- Five to ten human playtesters and resolution of serious issues.
- Human campaign clear times, including whether each sortie fits the intended 5-to-10-minute duration.
- In-game combat-distance review of exhaust haze and aircraft wear across health states on more than one display and GPU.
- Store and trademark clearance for Skybreak before storefront submission, plus the hardware and human release gates above.
