# Run from Windows PowerShell or PowerShell 7. No system-wide Python installation.
param([switch]$LocalPython)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$root = Split-Path -Parent $PSScriptRoot
$envPath = Join-Path $root '.venv'
$python = Join-Path $envPath 'Scripts\python.exe'
if (-not (Test-Path -LiteralPath $python)) {
    $base = ''
    if (-not $LocalPython -and (Get-Command py.exe -ErrorAction SilentlyContinue)) {
        try { $base = & py.exe -3.13 -c 'import sys; print(sys.executable if sys.maxsize > 2**32 else str())' 2>$null } catch { $base = '' }
        if ($LASTEXITCODE -ne 0) { $base = '' }
    }
    if (-not $base) {
        $dist = Join-Path $root '.venv/base-3.13.17'
        $base = Join-Path $dist 'tools/python.exe'
        if (-not (Test-Path -LiteralPath $base)) {
            Write-Output 'Fetching the Python Software Foundation x64 runtime for this folder.'
            $package = Join-Path $envPath 'python.3.13.17.zip'
            New-Item -ItemType Directory -Path $envPath -Force | Out-Null
            Invoke-WebRequest -Uri 'https://api.nuget.org/v3-flatcontainer/python/3.13.17/python.3.13.17.nupkg' -OutFile $package -UseBasicParsing
            if ((Get-FileHash -LiteralPath $package -Algorithm SHA256).Hash -ne 'DCE409744B088F94C6E37BA41F8100C384C27E029E843237364C602D30D475E5') {
                throw 'Unexpected Python runtime checksum. The package has not been executed.'
            }
            Add-Type -AssemblyName System.IO.Compression.FileSystem
            [System.IO.Compression.ZipFile]::ExtractToDirectory($package,$dist)
        }
    }
    & $base -m venv $envPath
    if ($LASTEXITCODE -ne 0) { throw 'Could not create .venv. Install 64-bit Python 3.13.' }
}
& $python -c 'import sys; sys.exit(0 if sys.version_info[:2]==(3,13) and sys.maxsize > 2**32 else 1)'
if ($LASTEXITCODE -ne 0) { throw 'This installer uses 64-bit Python 3.13. Check the Python version in .venv.' }
& $python -m pip install --disable-pip-version-check --only-binary=:all: -r (Join-Path $root 'requirements.txt')
if ($LASTEXITCODE -ne 0) { throw 'Failed to install requirements.txt. Check your connection to PyPI and retry.' }
& $python -m pip check
if ($LASTEXITCODE -ne 0) { throw 'A package dependency is missing or incompatible.' }
$model = Join-Path $root 'gesture\hand_landmarker.task'
$expected = 'fbc2a30080c3c557093b5ddfc334698132eb341044ccee322ccf8bcf3607cde1'
if (-not (Test-Path -LiteralPath $model) -or (Get-FileHash -LiteralPath $model -Algorithm SHA256).Hash -ne $expected) {
    $download = "$model.download"
    $address = 'https://storage.googleapis.com/mediapipe-models/hand_landmarker/hand_landmarker/float16/1/hand_landmarker.task'
    Invoke-WebRequest -Uri $address -OutFile $download -UseBasicParsing
    if ((Get-FileHash -LiteralPath $download -Algorithm SHA256).Hash -ne $expected) {
        throw 'Hand Landmarker download failed its SHA-256 check. Original file unchanged.'
    }
    Move-Item -LiteralPath $download -Destination $model -Force
}
& $python -m unittest discover -s (Join-Path $root 'gesture')
if ($LASTEXITCODE -ne 0) { throw 'Tracker checks failed. See diagnostic output above.' }
Write-Output 'Tracker ready. Run .\.venv\Scripts\python.exe gesture\server.py from the Skybreak folder.'

