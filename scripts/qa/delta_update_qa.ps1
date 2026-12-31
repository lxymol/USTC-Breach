param(
    [string]$OutDir = "$env:TEMP\ustc_r2_delta_qa",
    [int]$HttpPort = 18790
)

$ErrorActionPreference = "Stop"
$RepoRoot = (Resolve-Path "$PSScriptRoot\..\..").Path
$GodotConsole = Join-Path $RepoRoot "tools\godot\Godot_v4.8-stable_win64_console.exe"
$ExePath = Join-Path $RepoRoot "build\USTC_Campus_Combat.exe"
$BasePck = Join-Path $RepoRoot "build\USTC_Base.pck"
$BuildDeltaPy = Join-Path $RepoRoot "tools\build_delta.py"
$ReleaseWorkflow = Join-Path $RepoRoot ".github\workflows\release.yml"
$PublishPs1 = Join-Path $RepoRoot "tools\publish_github.ps1"

function Resolve-PythonExe {
    $candidates = @(
        (Get-Command python -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source -ErrorAction SilentlyContinue),
        "C:\Users\13043\.cache\codex-runtimes\codex-primary-runtime\dependencies\python\python.exe",
        "$env:LOCALAPPDATA\Programs\Python\Python312\python.exe",
        "$env:LOCALAPPDATA\Programs\Python\Python311\python.exe",
        "C:\Python312\python.exe",
        "C:\Python311\python.exe"
    )
    foreach ($c in $candidates) {
        if ($c -and (Test-Path $c) -and ($c -notmatch "WindowsApps\\python")) {
            return $c
        }
    }
    throw "Could not find a working Python interpreter (outside WindowsApps store stub)."
}

$PythonExe = Resolve-PythonExe
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

function Clear-QaUserUpdates {
    $appDataRoot = Join-Path $env:APPDATA "Godot\app_userdata"
    if (-not (Test-Path $appDataRoot)) { return }
    Get-ChildItem $appDataRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object {
        $updDir = Join-Path $_.FullName "updates"
        if (Test-Path $updDir) {
            Remove-Item (Join-Path $updDir "active_patch.json") -Force -ErrorAction SilentlyContinue
            Get-ChildItem $updDir -Filter "patch_*qa*.pck*" -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
        }
    }
}

Clear-QaUserUpdates

# 1. Verify GitHub release & delta tooling readiness
Write-Host "[R2 QA] Checking git status & release artifacts..."
$gitStatus = & git -C $RepoRoot status --porcelain
Write-Host "[R2 QA] git status lines: $(($gitStatus | Measure-Object).Count)"

foreach ($reqFile in @($ReleaseWorkflow, $BuildDeltaPy, $PublishPs1, $ExePath)) {
    if (-not (Test-Path $reqFile)) {
        throw "Missing required R2 artifact: $reqFile"
    }
}

# 2. Ensure baseline .pck exists (or export-pack it cleanly)
if (-not (Test-Path $BasePck)) {
    Write-Host "[R2 QA] Exporting baseline pack: $BasePck"
    & $GodotConsole --headless --path $RepoRoot --export-pack "Windows Desktop" $BasePck
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path $BasePck)) {
        throw "Failed to export baseline pack $BasePck"
    }
}

# 3. Verify tools/build_delta.py produces small delta patch (<20MB and <5% of .exe)
$StageServeDir = Join-Path $OutDir "serve"
New-Item -ItemType Directory -Force -Path $StageServeDir | Out-Null

$PatchVer = "4.0.1-qa"
$PatchVerCode = 40001
$ManifestJson = Join-Path $StageServeDir "update_manifest.json"

& $PythonExe $BuildDeltaPy `
    --project-dir $RepoRoot `
    --godot $GodotConsole `
    --from-base $BasePck `
    --out-dir $StageServeDir `
    --version $PatchVer `
    --version-code $PatchVerCode `
    --release-base-url ("http://127.0.0.1:" + $HttpPort) `
    --synthetic-delta-test
if ($LASTEXITCODE -ne 0) {
    throw "tools/build_delta.py failed with exit code $LASTEXITCODE"
}

if (-not (Test-Path $ManifestJson)) {
    throw "update_manifest.json was not generated at $ManifestJson"
}
$GeneratedPck = Get-ChildItem $StageServeDir -Filter "*.pck" | Select-Object -First 1
if ($GeneratedPck -eq $null) {
    throw "No delta .pck generated in $StageServeDir"
}

$ExeBytes = (Get-Item $ExePath).Length
$PckBytes = $GeneratedPck.Length
$RatioPct = [math]::Round(($PckBytes * 100.0) / $ExeBytes, 2)
Write-Host "[R2 QA] Delta pack size: $PckBytes bytes ($RatioPct% of $ExeBytes byte .exe)"
if ($PckBytes -ge 20MB -or $RatioPct -ge 5.0) {
    throw "Delta pack too large: $PckBytes bytes ($RatioPct%)"
}

# Test autoload extraction & detection logic in build_delta.py
$AutoloadTestPy = @"
import importlib.util
from pathlib import Path
spec = importlib.util.spec_from_file_location('build_delta', r'$BuildDeltaPy')
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)
proj_txt = Path(r'$RepoRoot\project.godot').read_text(encoding='utf-8')
autoloads = mod.extract_autoload_paths(proj_txt)
assert 'scripts/core/game_config.gd' in autoloads, f'missing game_config in {autoloads}'
assert 'scripts/net/network_manager.gd' in autoloads, f'missing network_manager in {autoloads}'
assert 'scripts/core/updater_manager.gd' not in autoloads, f'updater_manager must NOT be autoload: {autoloads}'
print('AUTOLOAD_DETECTION_OK')
"@
$AutoloadTestOut = & $PythonExe -c $AutoloadTestPy
if ($LASTEXITCODE -ne 0 -or ($AutoloadTestOut -notmatch "AUTOLOAD_DETECTION_OK")) {
    throw "build_delta.py autoload detection test failed: $AutoloadTestOut"
}

# 4. Serve update_manifest.json + delta .pck over local HTTP server and test isolated %TEMP% .exe
$IsoDir = Join-Path $env:TEMP ("ustc_r2_iso_" + [guid]::NewGuid().ToString("N").Substring(0, 8))
New-Item -ItemType Directory -Force -Path $IsoDir | Out-Null
$IsoExe = Join-Path $IsoDir "USTC_Campus_Combat.exe"
Copy-Item $ExePath $IsoExe -Force

$CrashDumpDir = Join-Path $env:LOCALAPPDATA "CrashDumps"
$DumpsBefore = if (Test-Path $CrashDumpDir) { (Get-ChildItem $CrashDumpDir -Filter "USTC_Campus_Combat*").Count } else { 0 }

$HttpProc = Start-Process -FilePath $PythonExe -WorkingDirectory $StageServeDir -ArgumentList @("-m", "http.server", "$HttpPort", "--bind", "127.0.0.1") -PassThru -WindowStyle Hidden
Start-Sleep -Seconds 1

try {
    $ManifestUrl = "http://127.0.0.1:$HttpPort/update_manifest.json"
    $StageOut = Join-Path $OutDir "stage"
    New-Item -ItemType Directory -Force -Path $StageOut | Out-Null

    $sOut = Join-Path $StageOut "stdout.txt"
    $sErr = Join-Path $StageOut "stderr.txt"
    $sProc = Start-Process -FilePath $IsoExe -WorkingDirectory $IsoDir -ArgumentList @(
        "--windowed", "--win-rect", "80,80,1280,720", "--mute",
        "--manifest-url", $ManifestUrl,
        "--qa-script", "res://scripts/qa/delta_verify_qa.gd",
        "--du-role", "stage", "--qa-out", $StageOut
    ) -RedirectStandardOutput $sOut -RedirectStandardError $sErr -PassThru -Wait

    $sErrLen = if (Test-Path $sErr) { (Get-Item $sErr).Length } else { 0 }
    if ($sProc.ExitCode -ne 0 -or $sErrLen -ne 0) {
        throw "Delta stage phase failed: exit=$($sProc.ExitCode) stderr=$sErrLen bytes"
    }

    # Relaunch isolated .exe so boot.tscn mounts user://updates/active_patch.json via ProjectSettings.load_resource_pack()
    $VerifyOut = Join-Path $OutDir "verify"
    New-Item -ItemType Directory -Force -Path $VerifyOut | Out-Null
    $vOut = Join-Path $VerifyOut "stdout.txt"
    $vErr = Join-Path $VerifyOut "stderr.txt"
    $vProc = Start-Process -FilePath $IsoExe -WorkingDirectory $IsoDir -ArgumentList @(
        "--windowed", "--win-rect", "80,80,1280,720", "--mute",
        "--qa-script", "res://scripts/qa/delta_verify_qa.gd",
        "--du-role", "verify", "--expected-version", $PatchVer,
        "--expected-marker", "res://delta_probe_qa.json", "--qa-out", $VerifyOut
    ) -RedirectStandardOutput $vOut -RedirectStandardError $vErr -PassThru -Wait

    $vErrLen = if (Test-Path $vErr) { (Get-Item $vErr).Length } else { 0 }
    $DumpsAfter = if (Test-Path $CrashDumpDir) { (Get-ChildItem $CrashDumpDir -Filter "USTC_Campus_Combat*").Count } else { 0 }
    $NewDumps = $DumpsAfter - $DumpsBefore

    Write-Host "R2 QA Summary: StageExit=$($sProc.ExitCode) VerifyExit=$($vProc.ExitCode) StageErr=$sErrLen VerifyErr=$vErrLen NewDumps=$NewDumps"
    if ($vProc.ExitCode -ne 0 -or $vErrLen -ne 0 -or $NewDumps -gt 0) {
        exit 1
    }
    exit 0
}
finally {
    if ($HttpProc -ne $null -and -not $HttpProc.HasExited) {
        Stop-Process -Id $HttpProc.Id -Force -ErrorAction SilentlyContinue
    }
    Clear-QaUserUpdates
    Remove-Item -Path $IsoDir -Recurse -Force -ErrorAction SilentlyContinue
}
