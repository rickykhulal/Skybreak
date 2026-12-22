# Build Skybreak using the Windows Standard editor and its matching release template.
param([switch]$Check)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$local = Join-Path $root '.tools'
$game = Join-Path $root 'game'
$output = Join-Path $root 'build'
$editor = Join-Path $local 'godot.exe'
$template = Join-Path $local 'templates/windows_release_x86_64.exe'
$exe = Join-Path $output 'Skybreak.exe'
New-Item -ItemType Directory -Path $local,$output -Force | Out-Null
function Test-SkybreakFile([string]$File, [string]$Expected) {
    if (-not (Test-Path -LiteralPath $File -PathType Leaf)) { throw "Missing $File. See the setup steps in README.md." }
    if ((Get-FileHash -LiteralPath $File -Algorithm SHA256).Hash -ne $Expected) { throw "Unexpected version of $File. Use Godot 4.8 stable Standard for Windows x64." }
}
Test-SkybreakFile $editor '8C7728414C31641C0CE9411DC0E00F2F06915890D7FBF94E63B6592379EE491C'
Test-SkybreakFile $template '582330ED96D4981BC408E6DB5CF2C46033C5E46C43254F229A6AB1EE1711F9EB'
function Invoke-SkybreakGodot([string]$Name, [string[]]$Options) {
    $log = Join-Path $local ($Name + '.log')
    $err = Join-Path $local ($Name + '.err')
    Write-Host "Running $Name. Log at $log"
    # The editor binary supports headless export on every supported Windows build.
    # Prefer it here because some Windows hosts reject the console-subsystem copy
    # with CreateProcess error 193 even though the editor binary runs normally.
    Remove-Item -LiteralPath $log,$err -Force -ErrorAction SilentlyContinue
    $arguments = @('--headless','--path','game') + $Options
    $argument_string = ($arguments | ForEach-Object { if ($_ -match '[\s]') { '"' + $_ + '"' } else { $_ } }) -join ' '
    $process = Start-Process -FilePath $editor -ArgumentList $argument_string -WorkingDirectory $root -Wait -PassThru -NoNewWindow -RedirectStandardOutput $log -RedirectStandardError $err
    $combined = @((Get-Content -LiteralPath $log -ErrorAction SilentlyContinue),(Get-Content -LiteralPath $err -ErrorAction SilentlyContinue))
    if ($process.ExitCode -ne 0 -or ($combined -match 'ERROR:|Parse Error|SCRIPT ERROR')) {
        Get-Content -LiteralPath $log -Tail 30
        Get-Content -LiteralPath $err -Tail 30
        throw "Godot $Name failed. Review $log"
    }
}
Invoke-SkybreakGodot 'import' @('--editor','--import')
Invoke-SkybreakGodot 'export' @('--export-release','Windows Desktop',$exe)
if (-not (Test-Path -LiteralPath $exe)) { throw 'Export did not create the executable.' }
if ($Check) {
    $result = Join-Path $local 'export-self-test.log'
    $errors = Join-Path $local 'export-self-test.err'
    Remove-Item -LiteralPath $result,$errors -Force -ErrorAction SilentlyContinue
    $app = Start-Process -FilePath $exe -ArgumentList '-- --self-test' -WorkingDirectory $root -Wait -WindowStyle Hidden -PassThru -RedirectStandardOutput $result -RedirectStandardError $errors
    $combined = @((Get-Content -LiteralPath $result -ErrorAction SilentlyContinue),(Get-Content -LiteralPath $errors -ErrorAction SilentlyContinue))
    if ($app.ExitCode -ne 0 -or -not ($combined -match 'Skybreak self-test PASS') -or ($combined -match 'ERROR:|SCRIPT ERROR|Parse Error')) {
        Get-Content -LiteralPath $result -Tail 40 -ErrorAction SilentlyContinue
        Get-Content -LiteralPath $errors -Tail 40 -ErrorAction SilentlyContinue
        throw "Self-test failed. Review $result"
    }
    Get-Content -LiteralPath $result -Tail 4
}
Write-Output "Ready at $exe"
