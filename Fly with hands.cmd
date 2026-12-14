@echo off
setlocal
cd /d "%~dp0"
if not exist "build\Skybreak.exe" (
  echo Run tools\build.ps1 to create the game first.
  pause
  exit /b 1
)
if not exist ".venv\Scripts\python.exe" goto setup
if not exist "gesture\hand_landmarker.task" goto setup
".venv\Scripts\python.exe" -c "import mediapipe, cv2, numpy" >nul 2>&1
if not errorlevel 1 goto ready
:setup
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "tools\setup_tracker.ps1"
if errorlevel 1 (
  echo Tracker setup failed. You can still play with the keyboard from build\Skybreak.exe.
  pause
  exit /b 1
)
:ready
echo Hold a relaxed hand steady for three seconds. Press Q in the camera window to stop tracking.
start "Skybreak" "build\Skybreak.exe"
".venv\Scripts\python.exe" "gesture\server.py"
if errorlevel 1 pause
