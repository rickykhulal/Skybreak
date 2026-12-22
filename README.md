# Skybreak

**Made by GPT 6.3 Astra xhigh**

**[Download Skybreak 1.2.0 for Windows (portable ZIP)](https://github.com/rickykhulal/flight-simu/releases/latest/download/Skybreak-Windows.zip)** · [Setup installer, release notes and checksums](https://github.com/rickykhulal/flight-simu/releases/latest)

Skybreak is the current working title. Public source and Windows downloads are available from the [Skybreak GitHub repository](https://github.com/rickykhulal/flight-simu). Project-created source code, game content, artwork and music are reserved under [LICENSE.txt](LICENSE.txt) and are not licensed for reuse. Third-party materials retain their separate terms in [Assets and licenses](docs/Assets.md).

A single-player flight game for 64-bit Windows. Learn the controls in Flight School, explore the islands in Free Flight, fly six campaign sorties, or try for a personal best in Dogfight Arena. Keyboard controls work immediately. A gamepad and webcam are optional.

[Windows release notes and measured results](docs/Tests.md) · [Assets and licenses](docs/Assets.md) · [Complete source listing](docs/Source.md)

![Skybreak running on Windows](docs/Skybreak.png)

## Your first flight

1. Extract the entire package into a writable folder such as Documents. Open **build** and double-click **Skybreak.exe**. You can also use **Play Skybreak.cmd**. The game data is embedded in the executable. Keep the rest of the package for gestures, licensing and source. If you have only the source, follow [Run and build from source](#run-and-build-from-source) below.
2. Click **Flight School**, then **Launch flight**. You start airborne. Wait for the first prompt, tap **D** to bank right and **A** to roll back toward level. Short presses help. **S** lifts the nose and **W** lowers it.
3. Follow the 18 exercises at your own pace, including mouse aim. Gesture lessons have keyboard alternatives. Enable **Mouse aim** in Controls, then move the cursor off center for the mouse-aim exercise. **F1** opens the controls. **P** pauses or resumes. From the pause menu, use **Restart** to try again.
4. Choose **Free Flight** for an untimed flight without enemies. Press **M** to find the runway, **V** for cockpit view and **F11** to toggle fullscreen. Pause and choose **End flight** to finish.

## Optional webcam input

**Quick start** — Double-click **Fly with hands.cmd** in the extracted folder. It installs the tracker locally when needed and starts the game and camera. Allow the first setup to finish. Hold one hand still for three seconds. Press **Q** in the tracker window to stop it, even if the game has already closed.

For separate startup, use the folder that contains `gesture`, `tools` and `requirements.txt`. Internet access is needed for the first setup. The camera stays off during installation and tests.

1. In File Explorer, open that folder. Click the address bar, type `powershell`, and press Enter. Run this once and wait for “Tracker ready”.

   ```powershell
   powershell -ExecutionPolicy Bypass -File tools/setup_tracker.ps1
   ```

   The script uses 64-bit Python 3.13 if available via the Python launcher. Otherwise it downloads the Python Software Foundation's 3.13.17 runtime into `.venv`, checks SHA-256, creates the local environment with pip, installs [the pinned direct dependencies](requirements.txt), checks the model and runs the tests. On a fresh setup, append `-LocalPython` to force the project-local runtime. No activation or administrator account is required.
2. Connect the webcam. In Windows Settings, allow camera access for desktop apps. Close other apps using that camera. Sit in soft front light with room to move both hands. Run the tracker each time you want gestures.

   ```powershell
   ./.venv/Scripts/python.exe gesture/server.py
   ```

3. Hold one relaxed hand upright near the middle of the mirrored image for **three steady seconds**. Keep your wrist in view. Wait for tracking before bringing in the other hand. A fully spread palm adds power, so relax the fingers when you want constant throttle.
4. Leave the tracker running, open the game and start Flight School. Check **Settings → Gesture input** if the game shows disabled. Recenter with **J** in flight or **R** in the tracker window. Press **I** to hide or restore the game preview. Drag the preview to move it.
5. To stop tracking, focus the tracker window and press **Q** or Esc. Use Ctrl+C in its terminal if running without a window. Both programs can close independently.

The tracker processes images locally. Controls, the reduced JPEG preview and recalibration use separate UDP channels on `127.0.0.1`, ports 5005, 5006 and 5007 respectively. Images are neither recorded nor sent off the machine. Append `--no-preview` to suppress JPEG transmission or `--no-window` to hide the OpenCV window. Hiding the in-game preview alone leaves the tracking process running.

## Control reference

| Action | Keyboard | Hand | Gamepad |
|---|---|---|---|
| Bank left / right | A / D | Tilt wrist | Left stick horizontal |
| Nose down / up | W / S | Lower / raise hand | Left stick forward / back |
| Yaw left / right | Q / E | Move left / right | Right stick horizontal |
| Add / reduce power | Shift / Ctrl | Spread all fingers / fist | Right / left trigger |
| Boost | B | Push toward camera | Right shoulder |
| Landing gear | G | Thumbs up | Left shoulder |
| Guns | Hold Space | Pinch thumb and index | A |
| Missile | F | Index and middle fingers in a V | B |
| Select target | R | Second hand fist | X |
| Flares | C | Second hand open | Y |
| Change pinch action | [ or ] | Second hand swipe | D-pad left / right |
| Wingman attack / cover | F5 / F6 | — | Left-stick / right-stick click |
| Campaign payload | H | Use keyboard | Use keyboard |
| Cycle view | V | — | Back |
| Pause | P or Esc | — | Start |

In **Settings → Controls → Configure bindings**, remap keyboard axes, combat actions, gamepad axes and buttons, or system shortcuts. The Controls page also has mouse aim, pitch inversion, controller dead zone and response-curve options. Mouse aim steers toward the pointer's position relative to the center of the game window.

- **V** cycles chase, cockpit, cinematic and free orbit. In free orbit, drag with the right mouse button and scroll to zoom.
- **Tab** shows the mission board. **M** shows the map. **Esc** closes an open board or map first. **F3** toggles telemetry. **F11** toggles fullscreen.
- Select a game contact with **R**. Wait for the game's lock indicator before **F**. The bracket keys and swipe change the pinch action between guns and missiles. **Space** and **F** retain their own functions.
- Keyboard and controller axes take priority over the corresponding hand axis. When a hand disappears, its actions release. Packets expire after 240 ms. After 1.5 seconds without a previously tracked hand, automatic leveling assists when there is no manual axis input. Resume manually at any time.

### Missions and progression

| Campaign flight | Goal |
|---|---|
| Glass Harbor | Keep Lark above half strength until she reaches the beacon. |
| Ashen Gate | Follow the gold marker. Use H when the drop prompt appears. |
| First Light | Wait for identification and clear the three contacts before time runs out. |
| Iron Veil | Keep Northstar above half strength through two waves or until relief arrives. |
| Low Current | Fly through 18 gates across three linked stages. Use the next highlighted marker. |
| Skyfall | Defeat Leviathan before it leaves the islands. |

Dogfight Arena resupplies you between waves and keeps your five highest scores. In **Hangar**, spend credits on the Wasp, Vector or Talon, or equip the starter Kestrel. Speed, armor, missile and flare upgrades each have four levels. XP advances your rank. Free Flight awards no progression. The difficulty choices are Arcade, Normal and Realistic.

## Settings, performance and troubleshooting

The game starts in a 1280 × 720 window with a 1600 × 900 interface design and a 60 FPS cap. On first launch it selects Low, Medium or High from the detected graphics adapter type, processor count and system memory, then saves that choice. You can change the preset at any time. Resize the window or use F11. Render scale changes the 3D image separately from the HUD. Presets use 56% for Low, 74% for Medium, 90% for High and 100% for Ultra. Select the preset first, then fine-tune shadows, ambient occlusion, bloom, motion blur, tone mapping, lens flare, grain and camera shake. Choose Dawn, Noon, Sunset, Night or a ten-minute Cycle with Clear, Overcast, Rain, Fog or Storm.

| Problem | What to try |
|---|---|
| Starts slowly or black window | Give shader compilation time on first launch. Check the GPU driver and Vulkan support. Open the game log below for rendering errors. |
| Low FPS | Try 1280 × 720, Medium or Low, then reduce render scale. Disable ambient occlusion and shadows. Test Clear weather, turn off the preview and compare the same flight with F3 after warm-up. |
| Setup cannot install | Check access to NuGet, PyPI and Google Storage. Retry the same setup command. On another PC, recreate the local environment from the project source. Python environments contain machine-specific paths. |
| Blank camera or no hand | Close video-call apps, check desktop camera access, then try appending `--camera 1` to the server command. Keep flying with the keyboard while diagnosing. |
| Calibration resets or tracking flickers | Stabilize the camera, light the palm from the front, avoid backlight and overlapping hands, and keep all fingertips in the frame. Recenter with J. |
| Steering feels jittery or weak | Adjust the three sensitivity sliders. For persistent tuning, edit `gesture/config.json` with the tracker stopped. Increase `dead_zone` slightly for drift. Check the axis mapping and ranges before restarting. |
| Offline or port busy | Run just one game and one tracker. Match the three ports in `gesture/config.json` and `game/data/tuning.json`. Rebuild after changing game source data. |
| No spoken calls | Raise Master and Flight + radio. English speech uses an installed Windows voice when available. The synthesized radio cue also works without a voice. |

Open `%APPDATA%/Godot/app_userdata/Skybreak` in Explorer for `pilot.json`, `settings.json` and `logs/skybreak.log`. Back up your pilot file before changing installations. For a settings reset, exit the game and rename `settings.json`. Tracker logs are in `%LOCALAPPDATA%/Skybreak/tracker.log`. Gameplay tuning, difficulty values, defaults and input timing are in `game/data/tuning.json`. [Tracker details](docs/Tracker.md) cover mapping, calibration and diagnostics.

**Measurement limits.** F3 reports FPS and the age of an accepted control packet, measured from the tracker frame timestamp. This excludes exposure, camera buffering before capture and display scanout. Synthetic UDP tests exercise timing and recovery. Three short 1080p opening-flight samples on the GTX 1650 measured 102.3 to 102.9 FPS at High with FSR 2, with median frame times of 9.766 to 9.800 ms and p95 values of 10.747 to 11.528 ms across 300 frames at a 1920 × 1055 drawable resolution. A temporary eight-enemy stress sample measured 98.7 FPS, with 10.352 ms median and 12.897 ms p95. These short runs do not establish performance on weaker hardware or during long, weather-heavy sessions. The separate 720p benchmark varied sharply between presets. See [the full conditions and results](docs/Tests.md). Physical hand-to-screen timing under 80 ms remains unverified. A second-PC install, real camera lighting and physical gamepad feel remain hands-on checks.

## Run and build from source

The game uses **Godot 4.8 stable, Standard Windows x86-64**, GDScript, Forward+ and Vulkan. The standalone game runs without the editor or Python. For source commands, open PowerShell in the project root. The local editor is `.tools/godot.exe` and its console entry point is `.tools/godot_console.exe`. The development tools are already in the original workspace. The distribution ZIP omits those large tool binaries. To rebuild from a fresh extraction, follow these steps.

1. Download [Godot 4.8 Windows Standard](https://github.com/godotengine/godot-builds/releases/download/4.8-stable/Godot_v4.8-stable_win64.exe.zip) and the matching [4.8 export templates](https://github.com/godotengine/godot-builds/releases/download/4.8-stable/Godot_v4.8-stable_export_templates.tpz). Save both in the project root for these commands.
2. Extract the matching Windows files in PowerShell. This step is only for a new source copy.

   ```powershell
   New-Item -ItemType Directory -Path .tools -Force
   tar.exe -xf Godot_v4.8-stable_win64.exe.zip -C .tools
   Copy-Item .tools/Godot_v4.8-stable_win64.exe .tools/godot.exe
   Copy-Item .tools/Godot_v4.8-stable_win64_console.exe .tools/godot_console.exe
   tar.exe -xf Godot_v4.8-stable_export_templates.tpz -C .tools templates/windows_release_x86_64.exe
   ```

3. Run **powershell -NoProfile -ExecutionPolicy Bypass -File tools/build.ps1 -Check** from the project root. The script checks SHA-256 for the editor, console and template, imports the project, exports the Windows release and runs a muted menu-to-flight check. It writes **build/Skybreak.exe**. No manual scene construction is needed. Omit **-Check** to skip the graphics run. The executable is unsigned.

Run the import after a clean checkout or regenerating assets. The second command launches the full game. To edit, import `game/project.godot` in Godot's project manager.

```powershell
./.tools/godot_console.exe --headless --editor --path game --import
./.tools/godot.exe --path game
```

### Milestone checks

Close each instance before the next launch. The [acceptance checklist](docs/04-Milestones.md) expands these checks.

| Stage | PowerShell command | Check |
|---|---|---|
| M1 | `./.tools/godot.exe --path game -- --slice=1` | Empty sky, bank and climb, keyboard override, hand-loss recovery. |
| M2 | `./.tools/godot.exe --path game -- --slice=2` | Coast, runway, one drone, tracers and hit feedback. |
| M3 | `./.tools/godot.exe --path game -- --slice=3` | Arena waves, labels, radar, lock cues, map and preview. |
| M4 | `./.tools/godot.exe --path game` | Complete a lesson, launch a campaign flight, check hangar and audio, restart and confirm saved progress. |
| M5 | `powershell -ExecutionPolicy Bypass -File tools/build.ps1` | Close the editor and launch `./build/Skybreak.exe`. Test first with the keyboard, then with the tracker. Compare graphics presets using F3. |

For a local graphics benchmark, close the game and run `./.tools/godot_console.exe --path game --resolution 1280x720 --audio-driver Dummy --script res://tests/benchmark.gd`. Leave its window visible and keep the size fixed. It warms up for 180 frames and measures the next 300 frames per preset. Compare FPS and median and 95th-percentile frame times across repeated runs. The preset numbers are 0 for Low, 1 for Medium, 2 for High and 3 for Ultra.

### Automated tests

Run tracker setup first and close any game and tracker instances. For the full suite run `powershell -NoProfile -ExecutionPolicy Bypass -File tools/verify.ps1 -Graphics`. Omit `-Graphics` for headless checks. These checks use the local model, simulated poses, headless Godot and audio-mixer output. They do not access your webcam.

```powershell
./.venv/Scripts/python.exe -m unittest discover -s gesture -v
./.tools/godot_console.exe --headless --path game --script res://tests/flight_test.gd
./.tools/godot_console.exe --headless --path game --script res://tests/input_test.gd
./.tools/godot_console.exe --headless --path game --script res://tests/profile_test.gd
./.tools/godot_console.exe --headless --path game --script res://tests/mission_test.gd
./.tools/godot_console.exe --headless --path game --script res://art/fleet_test.gd
./.tools/godot_console.exe --headless --path game --script res://audio/test_audio.gd
./.tools/godot_console.exe --headless --path game --script res://art/check_combat.gd
./.tools/godot_console.exe --headless --path game --script res://tests/smoke.gd
./.tools/godot_console.exe --headless --path game --script res://tests/training.gd
```

For the end-to-end loopback check, close other instances and prepare two terminals. Run the receiver in the first, then start the synthetic tracker in the second within five seconds.

```powershell
./.tools/godot_console.exe --headless --path game --script res://tests/link_test.gd
```

```powershell
./.venv/Scripts/python.exe gesture/server.py --demo --no-window --seconds 22
```

Look for received samples, bank movement, preview, assist and recovery. To test disconnected behavior while playing, run `./.venv/Scripts/python.exe gesture/server.py --no-camera --no-window`. Stop it with Ctrl+C.

## Asset checklist and licensing

| Included material | Source and terms |
|---|---|
| Aircraft, carrier, ground objective, fallback mesh, liveries | Original procedural meshes and materials in `game/art`. [Aircraft catalogue](docs/Aircraft.md) lists geometry, LOD and the low-poly Scout fallback. |
| Islands, town, runway, water, weather and surface maps | Original Godot geometry and shaders in `game/world`. The [world guide](docs/World.md) gives the isolated NumPy and Pillow versions for `game/world/bake.py`, HDR checksums and import settings. No ambientCG texture is required. |
| Sky lighting | Poly Haven [Kloofendal 48d Partly Cloudy Pure Sky](https://polyhaven.com/a/kloofendal_48d_partly_cloudy_puresky) and [Kloppenheim 06 Pure Sky](https://polyhaven.com/a/kloppenheim_06_puresky), [CC0](https://polyhaven.com/license). Both HDR files live in `game/world`. |
| Fonts | [Barlow and Barlow Condensed](https://github.com/jpt/barlow) and [IBM Plex Mono](https://github.com/IBM/plex), SIL Open Font License 1.1. Retain the notices in `game/fonts`. |
| Music, engine, cockpit, wind and cues | All 16 WAV files are project originals. Regenerate with `./.venv/Scripts/python.exe tools/audio.py`. [Audio details](docs/Audio.md) describe the layers and optional Windows speech. No voice files are distributed. |
| Hand model | Google's [MediaPipe Hand Landmarker FP16 v1](https://storage.googleapis.com/mediapipe-models/hand_landmarker/hand_landmarker/float16/1/hand_landmarker.task) is verified during setup. See [MediaPipe's Apache 2.0 notice](gesture/LICENSE-MediaPipe.txt) and [tracker notes](docs/Tracker.md). |
| Engine and packages | [Godot Engine](https://godotengine.org/license/) uses the MIT license. Preserve its [third-party notices](https://godotengine.org/license/#third-party). The optional tracker installs MediaPipe and OpenCV contrib under Apache 2.0, Pillow under the HPND license and NumPy under BSD terms. Their installed distributions include additional licenses. |

### Project guide and roadmap

Read the [architecture](docs/01-Architecture.md), [work packages](docs/02-Work-Packages.md), [integration contract](docs/03-Contract.md) and [milestones](docs/04-Milestones.md). Start in `game/main.gd` for the scene lifecycle, `game/core` for simulation and missions, `game/ui` for menus and HUD, and `gesture/server.py` for the separate input process.

Future work starts with a webcam and frame-time test matrix across Windows PCs. Additional aircraft can reuse the fleet and hangar interfaces. Multiplayer would add authoritative session state and synchronized missions. A VR version would need OpenXR controls, cockpit-scale instruments and dedicated comfort and performance testing.
