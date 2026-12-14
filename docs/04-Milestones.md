# Skybreak • 04 • Build and acceptance order

Use a PowerShell terminal opened in the project directory. The commands assume the local tools supplied by setup. Run each in the same directory. Close the previous instance before launching another. For tracker checks run .\.venv\Scripts\python.exe gesture/server.py in a separate terminal and hold a relaxed hand still for three seconds. Q closes its focused debug window. The acceptance paths below also work on the final project.

## M1 • Flight slice

Run .\.tools\godot.exe --path game -- --slice=1

- [ ] Empty sky, stable trim and visible bank, climb and rudder commands.
- [ ] Alternate keyboard with the tracker. Remove hand for two seconds and check recovery.
- [ ] Run .\.tools\godot_console.exe --headless --path game --script res://tests/flight_test.gd and .\.venv\Scripts\python.exe -m unittest discover -s gesture

## M2 • World and contact

Run .\.tools\godot.exe --path game -- --slice=2

- [ ] Inspect terrain, coast and runway using V. Compare contact marker and tracers.
- [ ] Hold Space until a hit. Verify visible feedback and check ground collision.

## M3 • Combat instrumentation

Run .\.tools\godot.exe --path game -- --slice=3

- [ ] Cycle contacts with R. Verify tone, reticle, lead and F. Test C under threat.
- [ ] Check distant arrows, health, radar and friendly flight. Drag preview and open F3.

## M4 • Full loop

Run .\.tools\godot.exe --path game

- [ ] Choose training, arena, free flight and campaign from menu. Check briefings and objectives.
- [ ] Pause, change audio, retry and return home. Verify reward, purchase and save persistence.

## M5 • Delivery

Run powershell -ExecutionPolicy Bypass -File tools/build.ps1 then .\build\Skybreak.exe

- [ ] Verify keyboard boot with tracker off. Repeat with tracker. Test presets and all weather.
- [ ] Compare F3 after warming up. Record resolution, quality, FPS and latency with test conditions.
- [ ] Follow README on a separate Windows PC before claiming cross-machine results.
