# No physical camera or interactive gameplay is required for this suite.
param([switch]$Graphics)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$python = Join-Path $root '.venv/Scripts/python.exe'
$editor = Join-Path $root '.tools/godot.exe'
Push-Location -LiteralPath $root
try {
    & $python -m unittest discover -s gesture -v
    if ($LASTEXITCODE -ne 0) { throw 'Gesture unit tests failed.' }
    function Invoke-FlightTest([string]$File, [switch]$Render) {
        $log = Join-Path $root ('.tools/test-' + [IO.Path]::GetFileNameWithoutExtension($File) + '.log')
        $err = $log + '.err'
        $options = '--headless'
        if ($Render) { $options = '--audio-driver Dummy' }
        $process = Start-Process -FilePath $editor -ArgumentList "$options --path game --script res://$File" -WorkingDirectory $root -Wait -PassThru -NoNewWindow -RedirectStandardOutput $log -RedirectStandardError $err
        $combined = @((Get-Content -LiteralPath $log -ErrorAction SilentlyContinue),(Get-Content -LiteralPath $err -ErrorAction SilentlyContinue))
        if ($process.ExitCode -ne 0 -or ($combined -match 'ERROR:|SCRIPT ERROR|Parse Error')) {
            Get-Content -LiteralPath $log -Tail 24
            Get-Content -LiteralPath $err -Tail 24
            throw "Failed $File"
        }
        Write-Host $File (Get-Content -LiteralPath $log -Tail 1)
    }
    foreach ($case in @('tests/flight_test.gd','tests/input_test.gd','tests/wingman_command_test.gd','tests/graphics_test.gd','tests/profile_test.gd','tests/save_store_test.gd','tests/campaign_test.gd','tests/mission_test.gd','tests/ui_control_test.gd','tests/hud_control_test.gd','tests/airframe_damage_test.gd','art/fleet_test.gd','art/check_combat.gd','audio/test_audio.gd','tests/smoke.gd','tests/training.gd')) {
        Invoke-FlightTest $case
    }
    if ($Graphics) { Invoke-FlightTest 'tests/smoke.gd' -Render }
    $sender = Start-Process -FilePath $python -ArgumentList @('gesture/server.py','--demo','--no-window','--seconds','23') -WorkingDirectory $root -WindowStyle Hidden -PassThru -RedirectStandardOutput '.tools/demo.txt' -RedirectStandardError '.tools/demo.err'
    # Keep the native process handle alive until Windows PowerShell reads the exit code.
    $null = $sender.Handle
    Invoke-FlightTest 'tests/link_test.gd'
    $sender.WaitForExit()
    if ($sender.ExitCode -ne 0) { throw 'Demo failed. Check .tools/demo.err.' }
    Write-Host 'Skybreak checks passed.'
} finally {
    Pop-Location
}
