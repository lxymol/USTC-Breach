param(
    [string]$OutDir = "$env:TEMP\ustc_r5_wall_qa"
)

$ErrorActionPreference = "Stop"
$RepoRoot = (Resolve-Path "$PSScriptRoot\..\..").Path
$ExePath = Join-Path $RepoRoot "build\USTC_Campus_Combat.exe"

if (-not (Test-Path $ExePath)) {
    Write-Error "Missing exported Release executable: $ExePath"
    exit 1
}

New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$IsoDir = Join-Path $env:TEMP ("ustc_r5_iso_" + [guid]::NewGuid().ToString("N").Substring(0, 8))
New-Item -ItemType Directory -Force -Path $IsoDir | Out-Null

$CrashDumpDir = Join-Path $env:LOCALAPPDATA "CrashDumps"
$DumpsBefore = if (Test-Path $CrashDumpDir) { (Get-ChildItem $CrashDumpDir -Filter "USTC_Campus_Combat*").Count } else { 0 }

try {
    # 1. Solo verification (grounded, mid-air, physics/raycast/movement block, rifle+Q blast, cap, reset)
    $SoloOut = Join-Path $OutDir "solo"
    New-Item -ItemType Directory -Force -Path $SoloOut | Out-Null
    $sOut = Join-Path $SoloOut "stdout.txt"
    $sErr = Join-Path $SoloOut "stderr.txt"
    $sProc = Start-Process -FilePath $ExePath -WorkingDirectory $IsoDir -ArgumentList @(
        "--windowed", "--win-rect", "60,60,1280,720", "--mute",
        "--qa-script", "res://scripts/qa/barrier_wall_qa.gd",
        "--wall-role", "solo", "--qa-out", $SoloOut
    ) -RedirectStandardOutput $sOut -RedirectStandardError $sErr -PassThru -Wait
    $sErrLen = if (Test-Path $sErr) { (Get-Item $sErr).Length } else { 0 }
    if ($sProc.ExitCode -ne 0 -or $sErrLen -ne 0) {
        throw "R5 solo QA failed: exit=$($sProc.ExitCode) stderr=$sErrLen"
    }

    # 2. Multi-instance MP verification (Host + Client + Late-Join Client)
    $DualOut = Join-Path $OutDir "dual"
    New-Item -ItemType Directory -Force -Path $DualOut | Out-Null
    $hOut = Join-Path $DualOut "host_stdout.txt"
    $hErr = Join-Path $DualOut "host_stderr.txt"
    $cOut = Join-Path $DualOut "client_stdout.txt"
    $cErr = Join-Path $DualOut "client_stderr.txt"
    $lOut = Join-Path $DualOut "late_stdout.txt"
    $lErr = Join-Path $DualOut "late_stderr.txt"

    $hProc = Start-Process -FilePath $ExePath -WorkingDirectory $IsoDir -ArgumentList @(
        "--windowed", "--win-rect", "20,60,860,500", "--mute", "--port", "17782",
        "--qa-script", "res://scripts/qa/barrier_wall_qa.gd",
        "--wall-role", "mp_host", "--qa-out", $DualOut
    ) -RedirectStandardOutput $hOut -RedirectStandardError $hErr -PassThru
    $null = $hProc.Handle

    Start-Sleep -Seconds 6

    $cProc = Start-Process -FilePath $ExePath -WorkingDirectory $IsoDir -ArgumentList @(
        "--windowed", "--win-rect", "900,60,860,500", "--mute", "--port", "17782",
        "--qa-script", "res://scripts/qa/barrier_wall_qa.gd",
        "--wall-role", "mp_client", "--qa-out", $DualOut
    ) -RedirectStandardOutput $cOut -RedirectStandardError $cErr -PassThru
    $null = $cProc.Handle

    $cDeadline = (Get-Date).AddSeconds(90)
    while (-not $cProc.HasExited -and (Get-Date) -lt $cDeadline) {
        Start-Sleep -Milliseconds 300
    }
    if (-not $cProc.HasExited) { Stop-Process -Id $cProc.Id -Force -ErrorAction SilentlyContinue } else { $cProc.WaitForExit() }

    # Launch lateclient sequentially AFTER mp_client exits so at most 2 .exe instances run concurrently
    $lProc = Start-Process -FilePath $ExePath -WorkingDirectory $IsoDir -ArgumentList @(
        "--windowed", "--win-rect", "900,60,860,500", "--mute", "--port", "17782",
        "--qa-script", "res://scripts/qa/barrier_wall_qa.gd",
        "--wall-role", "lateclient", "--qa-out", $DualOut
    ) -RedirectStandardOutput $lOut -RedirectStandardError $lErr -PassThru
    $null = $lProc.Handle

    $hlDeadline = (Get-Date).AddSeconds(90)
    while ((-not $hProc.HasExited -or -not $lProc.HasExited) -and (Get-Date) -lt $hlDeadline) {
        Start-Sleep -Milliseconds 300
    }
    if (-not $hProc.HasExited) { Stop-Process -Id $hProc.Id -Force -ErrorAction SilentlyContinue } else { $hProc.WaitForExit() }
    if (-not $lProc.HasExited) { Stop-Process -Id $lProc.Id -Force -ErrorAction SilentlyContinue } else { $lProc.WaitForExit() }

    $hErrLen = if (Test-Path $hErr) { (Get-Item $hErr).Length } else { 0 }
    $cErrLen = if (Test-Path $cErr) { (Get-Item $cErr).Length } else { 0 }
    $lErrLen = if (Test-Path $lErr) { (Get-Item $lErr).Length } else { 0 }
    $DumpsAfter = if (Test-Path $CrashDumpDir) { (Get-ChildItem $CrashDumpDir -Filter "USTC_Campus_Combat*").Count } else { 0 }
    $NewDumps = $DumpsAfter - $DumpsBefore

    Write-Host "R5 QA Summary: SoloExit=$($sProc.ExitCode) HostExit=$($hProc.ExitCode) ClientExit=$($cProc.ExitCode) LateExit=$($lProc.ExitCode) NewDumps=$NewDumps"
    if ($hProc.ExitCode -ne 0 -or $cProc.ExitCode -ne 0 -or $lProc.ExitCode -ne 0 -or $hErrLen -ne 0 -or $cErrLen -ne 0 -or $lErrLen -ne 0 -or $NewDumps -gt 0) {
        exit 1
    }
    exit 0
}
finally {
    Remove-Item -Path $IsoDir -Recurse -Force -ErrorAction SilentlyContinue
}
