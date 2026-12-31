param(
    [string]$OutDir = "$env:TEMP\ustc_r4_ui_qa"
)

$ErrorActionPreference = "Stop"
$RepoRoot = (Resolve-Path "$PSScriptRoot\..\..").Path
$ExePath = Join-Path $RepoRoot "build\USTC_Campus_Combat.exe"

if (-not (Test-Path $ExePath)) {
    Write-Error "Missing exported Release executable: $ExePath"
    exit 1
}

New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$IsoDir = Join-Path $env:TEMP ("ustc_r4_iso_" + [guid]::NewGuid().ToString("N").Substring(0, 8))
New-Item -ItemType Directory -Force -Path $IsoDir | Out-Null

$CrashDumpDir = Join-Path $env:LOCALAPPDATA "CrashDumps"
$DumpsBefore = if (Test-Path $CrashDumpDir) { (Get-ChildItem $CrashDumpDir -Filter "USTC_Campus_Combat*").Count } else { 0 }

try {
    # 1. Solo walkthrough (rebrand, icons, PlayerProfile, minimap)
    $SoloOut = Join-Path $OutDir "solo"
    New-Item -ItemType Directory -Force -Path $SoloOut | Out-Null
    $sOut = Join-Path $SoloOut "stdout.txt"
    $sErr = Join-Path $SoloOut "stderr.txt"
    $sProc = Start-Process -FilePath $ExePath -WorkingDirectory $IsoDir -ArgumentList @(
        "--windowed", "--win-rect", "60,60,1280,720", "--mute",
        "--qa-script", "res://scripts/qa/ui_rebrand_rename_qa.gd",
        "--ui4-role", "solo", "--qa-out", $SoloOut
    ) -RedirectStandardOutput $sOut -RedirectStandardError $sErr -PassThru -Wait
    $sErrLen = if (Test-Path $sErr) { (Get-Item $sErr).Length } else { 0 }
    if ($sProc.ExitCode -ne 0 -or $sErrLen -ne 0) {
        throw "R4 solo QA failed: exit=$($sProc.ExitCode) stderr=$sErrLen"
    }

    # 2. --nick CLI non-overwrite guard check
    $GuardOut = Join-Path $OutDir "nick_guard"
    New-Item -ItemType Directory -Force -Path $GuardOut | Out-Null
    $gOut = Join-Path $GuardOut "stdout.txt"
    $gErr = Join-Path $GuardOut "stderr.txt"
    $gProc = Start-Process -FilePath $ExePath -WorkingDirectory $IsoDir -ArgumentList @(
        "--headless", "--nick", "临时测试名",
        "--qa-script", "res://scripts/qa/ui_rebrand_rename_qa.gd",
        "--ui4-role", "nick_guard", "--qa-out", $GuardOut
    ) -RedirectStandardOutput $gOut -RedirectStandardError $gErr -PassThru -Wait
    $gErrLen = if (Test-Path $gErr) { (Get-Item $gErr).Length } else { 0 }
    if ($gProc.ExitCode -ne 0 -or $gErrLen -ne 0) {
        throw "R4 nick guard QA failed: exit=$($gProc.ExitCode) stderr=$gErrLen"
    }

    # 3. Dual-instance MP rename & minimap test
    $DualOut = Join-Path $OutDir "dual"
    New-Item -ItemType Directory -Force -Path $DualOut | Out-Null
    $hOut = Join-Path $DualOut "host_stdout.txt"
    $hErr = Join-Path $DualOut "host_stderr.txt"
    $cOut = Join-Path $DualOut "client_stdout.txt"
    $cErr = Join-Path $DualOut "client_stderr.txt"

    $hProc = Start-Process -FilePath $ExePath -WorkingDirectory $IsoDir -ArgumentList @(
        "--windowed", "--win-rect", "20,60,940,540", "--mute", "--port", "17781",
        "--qa-script", "res://scripts/qa/ui_rebrand_rename_qa.gd",
        "--ui4-role", "mp_host", "--qa-out", $DualOut
    ) -RedirectStandardOutput $hOut -RedirectStandardError $hErr -PassThru
    $null = $hProc.Handle

    Start-Sleep -Seconds 6

    $cProc = Start-Process -FilePath $ExePath -WorkingDirectory $IsoDir -ArgumentList @(
        "--windowed", "--win-rect", "970,60,940,540", "--mute", "--port", "17781",
        "--qa-script", "res://scripts/qa/ui_rebrand_rename_qa.gd",
        "--ui4-role", "mp_client", "--qa-out", $DualOut
    ) -RedirectStandardOutput $cOut -RedirectStandardError $cErr -PassThru
    $null = $cProc.Handle

    $deadline = (Get-Date).AddSeconds(90)
    while ((-not $hProc.HasExited -or -not $cProc.HasExited) -and (Get-Date) -lt $deadline) {
        Start-Sleep -Milliseconds 300
    }
    if (-not $hProc.HasExited) { Stop-Process -Id $hProc.Id -Force -ErrorAction SilentlyContinue } else { $hProc.WaitForExit() }
    if (-not $cProc.HasExited) { Stop-Process -Id $cProc.Id -Force -ErrorAction SilentlyContinue } else { $cProc.WaitForExit() }

    $hErrLen = if (Test-Path $hErr) { (Get-Item $hErr).Length } else { 0 }
    $cErrLen = if (Test-Path $cErr) { (Get-Item $cErr).Length } else { 0 }
    $DumpsAfter = if (Test-Path $CrashDumpDir) { (Get-ChildItem $CrashDumpDir -Filter "USTC_Campus_Combat*").Count } else { 0 }
    $NewDumps = $DumpsAfter - $DumpsBefore

    Write-Host "R4 QA Summary: SoloExit=$($sProc.ExitCode) GuardExit=$($gProc.ExitCode) HostExit=$($hProc.ExitCode) ClientExit=$($cProc.ExitCode) NewDumps=$NewDumps"
    if ($hProc.ExitCode -ne 0 -or $cProc.ExitCode -ne 0 -or $hErrLen -ne 0 -or $cErrLen -ne 0 -or $NewDumps -gt 0) {
        exit 1
    }
    exit 0
}
finally {
    Remove-Item -Path $IsoDir -Recurse -Force -ErrorAction SilentlyContinue
}
