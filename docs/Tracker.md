# Gesture tracker • Windows quick start

The game runs keyboard, mouse and a connected gamepad without a camera. To add hands, run from PowerShell at the project root.

1. Run `powershell -ExecutionPolicy Bypass -File tools/setup_tracker.ps1`. The script creates a local Python 3.13 virtual environment, installs the locked direct requirements, verifies the Apache-licensed model by SHA-256, and runs the offline checks. Internet is needed for the first installation.
2. Connect or enable your webcam. Frame yourself in even front light. Give Windows camera access to `python.exe` in `.venv/Scripts`.
3. Run `./.venv/Scripts/python.exe gesture/server.py` in PowerShell from the project root and allow camera access. Keep the terminal running. A compact preview with pose, skeleton and axes appears. At first, hold still for the three-second calibration, with one open relaxed hand centered in the preview.
4. Start `./build/Skybreak.exe` in another window. After hand loss, return the same hand. Pause with `P`. Recalibrate with J in flight or R in the preview. `Q` or Esc closes that window. Exiting either process is safe. When tracking ends, held actions release immediately.

## Controls and customization

Editable keys live in `gesture/config.json`. `camera` chooses the Windows camera index. Change it to 1, 2 and so on when needed. `fps` sets control delivery to 30–60 Hz. `width`, `height` and `preview_fps` tune image and network load. Three distinct local ports carry controls (5005), a reduced JPEG debug picture (5006) and the local recalibration request (5007). Choose different free ports at both ends if a program occupies one. The app binds only 127.0.0.1. The gesture listener checks only loopback senders. Webcam image pixels never leave the machine or get saved to disk.

The cheat sheet for gesture output is built into the game with F1. Primary hand controls. A palm tilt banks, hand rising climbs, hand moving right yaws right, an open palm advances throttle, a fist slows it, pinching index and thumb fires, raising index and middle fires one missile, and a thumbs-up toggles gear. A sustained push toward the camera triggers boost. The optional second hand opens for flares, fists for lock, and swipes for switching weapons. Hand movement axes act together so the player can combine movement and poses. Missing gestures never generate action edges. Configure `primary_map`, `secondary_map`, axis bindings, sensitivity and dead-zone under `gesture/config.json`. Restart the tracker after changing the file. The preview's roll, pitch and yaw sliders change sensitivity live until the next start. Sensitivity is also saved in `user://settings.json` when adjusted in game.

Neutral is sampled only when the assigned primary hand first appears and must be steady, with same-position checks, for three seconds. Frame movement or hand loss restarts the sample. Use R in the preview to restart it on purpose. The safety indicator reads LOST after 1.5 seconds. Current axis contributions stop, persistent levels expire, and the game's local level-hold system takes over if no manual input is active. Returning the assigned hand restores input without changing the neutral sample. If needed, use the optional `--camera N` command.

### How to remap input

Stop the tracker and save a backup of `gesture/config.json` before editing. Keep the JSON keys in double quotes. In `axes`, set `vertical` to `"-pitch"` to reverse the pitch direction. An empty string disconnects an axis. In `primary_map` or `secondary_map`, assign a pose to a supported action or use `""` to leave it unbound. The actions are `throttle_up`, `throttle_down`, `boost`, `gear`, `gun`, `missile`, `lock`, `flare`, `prev` and `next`. Choose `"Left"`, `"Right"` or `"auto"` for `primary`. Restart the tracker to reload the file.

The default `smoothing` value of 0.62 weights the newest axis sample at 62%. A smaller value reduces jitter but adds lag. `dead_zone` discards small movements close to the calibrated center. The default is 0.10. Change one setting at a time and try it in Free Flight. If controls feel reversed, verify the mirrored camera image and axis directions first.

## Offline verification and troubleshooting

`./.venv/Scripts/python.exe -m unittest discover -s gesture -v` checks the geometry classifier, neutral sampling, drift, smoothing, sensitivity mapping, actions, throttle, boost hysteresis, secondary swipes, missing/reacquired hand, invalid points, real local MediaPipe CPU startup on a dark frame, UDP packet schema, recalibration command and decodable preview image. The setup script runs this suite. `./.venv/Scripts/python.exe gesture/server.py --demo --no-window --seconds 22` sends a camera-free simulated session. `--no-camera --no-window` tests keyboard fallback. Windows diagnostics rotate at `%LOCALAPPDATA%/Skybreak/tracker.log`.

| Symptom | Action |
|---|---|
| Webcam blank / no camera | Quit video-conference apps. Select another `camera` index in the JSON or use `--camera 1`. Windows Settings, Privacy & security, Camera must allow desktop apps. The client still accepts keys. |
| Port bind error | Stop another Skybreak tracker. Check availability and update both `gesture/config.json` and `game/data/tuning.json` input ports together. |
| Calibration never completes | Place an open hand near screen center and remain still for three seconds. Avoid rapid camera movement, direct sunlight and heavily patterned backgrounds. Press R to restart. |
| Gestures misread | Use steady, diffuse front light and keep the whole hand visible. Configure the intended left or right primary, contrast against the background and move only one finger at a time. Tune `pinch_ratio` and named mappings. |
| LOW LIGHT | Increase room light and disable backlight from a window. The source pixels are sampled privately to set this indicator. |
| Stutters or delayed response | Shut down extra webcam users, use 640×480 and increase room light. Keep `fps` at 30. Debug JPEG defaults to 15 Hz. Detection uses current captured images and a bounded background worker. |
| Python/package errors | Re-run `tools/setup_tracker.ps1` from project root. It validates model checksum. For a fresh environment, append `-LocalPython` to use the project-local 64-bit Python runtime. Do not install multiple OpenCV wheels. |

The reported link timestamp begins when a camera frame arrives. It does not account for sensor exposure, camera encoding, display synchronization, or the game’s render scanout. The under-80 ms target needs a stopwatch/high-speed-camera trial on the actual webcam, GPU and display. The synthetic packet cadence and local CPU execution do not verify human perception or a true video-to-photon bound.

## Bundled model and terms

`gesture/hand_landmarker.task` is MediaPipe Hand Landmarker (Full, FP16) from Google AI Edge's official Google Cloud model distribution, pinned to SHA-256 `fbc2a30080c3c557093b5ddfc334698132eb341044ccee322ccf8bcf3607cde1` as produced during installation. It contains the hand detector and landmark detector, runs locally with MediaPipe Tasks and no internet after install. Both full-model component metadata identify MediaPipe, and MediaPipe is Apache 2.0. `gesture/LICENSE-MediaPipe.txt` contains the Apache 2.0 license. Required packages are pinned in root `requirements.txt`.

The pixels used in gesture classification are mirrored locally to match the on-screen hand. They are not written, uploaded or streamed outside loopback. The preview sends a reduced JPEG to the local game. Use --no-preview to disable transmission. Logging records status and errors, not images or hand coordinates.

