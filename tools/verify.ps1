# No physical camera or interactive gameplay is required for this suite.
param([switch]$Graphics)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$python = Join-Path $root '.venv/Scripts/python.exe'
$console = Join-Path $root '.tools/godot_console.exe'
Push-Location -LiteralPath $root
try {
    & $python -m unittest discover -s gesture -v
    if ($LASTEXITCODE -ne 0) { throw 'Gesture unit tests failed.' }
    function Invoke-FlightTest([string]$File, [switch]$Render) {
        $log = Join-Path $root ('.tools/test-' + [IO.Path]::GetFileNameWithoutExtension($File) + '.log')
        $options = @('--headless')
        if ($Render) { $options = @('--audio-driver','Dummy') }
        & $console @options --path game --script ('res://' + $File) *> $log
        if ($LASTEXITCODE -ne 0 -or (Select-String -LiteralPath $log -Pattern 'ERROR:|SCRIPT ERROR|Parse Error' -Quiet)) {
            Get-Content -LiteralPath $log -Tail 24
            throw "Failed $File"
        }
        Write-Host $File (Get-Content -LiteralPath $log -Tail 1)
    }
    foreach ($case in @('tests/flight_test.gd','tests/input_test.gd','tests/wingman_command_test.gd','tests/graphics_test.gd','tests/profile_test.gd','tests/save_store_test.gd','tests/campaign_test.gd','tests/mission_test.gd','tests/ui_control_test.gd','tests/hud_control_test.gd','art/fleet_test.gd','art/check_combat.gd','audio/test_audio.gd','tests/smoke.gd','tests/training.gd')) {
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
