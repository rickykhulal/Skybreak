@echo off
cd /d "%~dp0"
if not exist "build\Skybreak.exe" (
  echo Run tools\build.ps1 to create the game first.
  pause
  exit /b 1
)
start "Skybreak" "build\Skybreak.exe"
