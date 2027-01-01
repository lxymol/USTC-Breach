param(
    [string]$OutDir = "$env:TEMP\cf_wave3_mp_e2e",
    [int]$Port = 17787,
    [string]$GodotExe = ""
)

$ErrorActionPreference = "Stop"
$RepoRoot = (Resolve-Path "$PSScriptRoot\..\..").Path
$IsExportedExe = $false
if ([string]::IsNullOrWhiteSpace($GodotExe)) {
    $GodotCon = Join-Path $RepoRoot "tools\godot\Godot_v4.8-stable_win64_console.exe"
} else {
    $GodotCon = (Resolve-Path $GodotExe).Path
    $IsExportedExe = -not ((Split-Path $GodotCon -Leaf) -like "Godot_*")
}
$DriverPath = (Join-Path $RepoRoot "scripts\qa\wave3_mp_e2e_driver.gd").Replace('\', '/')

if (-not (Test-Path $GodotCon)) {
    Write-Error "Missing Godot/CampusFight executable: $GodotCon"
    exit 1
}
$ScriptArg = if ($IsExportedExe) { "res://scripts/qa/wave3_mp_e2e_driver.gd" } else { $DriverPath }

function Build-QaArgs([string]$UserDataDir, [string[]]$ExtraArgs) {
    $base = @("--headless", "--mute")
    if (-not $IsExportedExe) {
        $base += @("--path", $RepoRoot)
    }
    $base += @("--user-data-dir", $UserDataDir, "--", "--mute", "--qa-script", $ScriptArg)
    return $base + $ExtraArgs
}

if (Test-Path $OutDir) {
    Remove-Item -Path $OutDir -Recurse -Force -ErrorAction SilentlyContinue
}
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

$IsoRoot = Join-Path $env:TEMP ("cf_w3_iso_" + [guid]::NewGuid().ToString("N").Substring(0, 8))
New-Item -ItemType Directory -Force -Path $IsoRoot | Out-Null

try {
    # 1. Wave 3 Net Unit (EOS USTCE- Host + ForceRelays + 3-stage escalation + RemotePlayer interp + Updater)
    $unitDir = Join-Path $OutDir "net_unit"
    $udUnit = Join-Path $IsoRoot "ud_unit"
    $wdUnit = Join-Path $IsoRoot "wd_unit"
    New-Item -ItemType Directory -Force -Path $unitDir, $udUnit, $wdUnit | Out-Null
    $uOut = Join-Path $unitDir "stdout.txt"
    $uErr = Join-Path $unitDir "stderr.txt"
    $uProc = Start-Process -FilePath $GodotCon -WorkingDirectory $wdUnit -ArgumentList (Build-QaArgs $udUnit @("--w3-role", "net_unit", "--qa-out", $unitDir)) -RedirectStandardOutput $uOut -RedirectStandardError $uErr -PassThru
    $null = $uProc.Handle
    $uOk = $uProc.WaitForExit(90000)
    if (-not $uOk) { $uProc.Kill(); throw "wave3 net_unit timed out" }
    $uErrBytes = if (Test-Path $uErr) { (Get-Item $uErr).Length } else { 0 }
    Write-Host "=== WAVE3 NET_UNIT (Exit=$($uProc.ExitCode) STDERR_BYTES=$uErrBytes) ==="
    Get-Content $uOut
    if ($uErrBytes -gt 0) { Write-Host "---STDERR---"; Get-Content $uErr }

    # 2. Triple-Instance Headless LAN (USTC2-...) E2E: Host + Client1 + LateJoin Client2
    $e2eDir = Join-Path $OutDir "e2e"
    $udHost = Join-Path $IsoRoot "ud_host"
    $udClient = Join-Path $IsoRoot "ud_client"
    $udLate = Join-Path $IsoRoot "ud_late"
    $wdHost = Join-Path $IsoRoot "wd_host"
    $wdClient = Join-Path $IsoRoot "wd_client"
    $wdLate = Join-Path $IsoRoot "wd_late"
    New-Item -ItemType Directory -Force -Path $e2eDir, $udHost, $udClient, $udLate, $wdHost, $wdClient, $wdLate | Out-Null

    $hOut = Join-Path $e2eDir "host_stdout.txt"; $hErr = Join-Path $e2eDir "host_stderr.txt"
    $cOut = Join-Path $e2eDir "client_stdout.txt"; $cErr = Join-Path $e2eDir "client_stderr.txt"
    $lOut = Join-Path $e2eDir "late_stdout.txt"; $lErr = Join-Path $e2eDir "late_stderr.txt"

    $hProc = Start-Process -FilePath $GodotCon -WorkingDirectory $wdHost -ArgumentList (Build-QaArgs $udHost @("--w3-role", "host", "--port", "$Port", "--qa-out", $e2eDir)) -RedirectStandardOutput $hOut -RedirectStandardError $hErr -PassThru
    $null = $hProc.Handle

    Start-Sleep -Seconds 3

    $cProc = Start-Process -FilePath $GodotCon -WorkingDirectory $wdClient -ArgumentList (Build-QaArgs $udClient @("--w3-role", "client", "--port", "$Port", "--qa-out", $e2eDir)) -RedirectStandardOutput $cOut -RedirectStandardError $cErr -PassThru
    $null = $cProc.Handle

    $lProc = Start-Process -FilePath $GodotCon -WorkingDirectory $wdLate -ArgumentList (Build-QaArgs $udLate @("--w3-role", "lateclient", "--port", "$Port", "--qa-out", $e2eDir)) -RedirectStandardOutput $lOut -RedirectStandardError $lErr -PassThru
    $null = $lProc.Handle

    $deadline = (Get-Date).AddSeconds(95)
    while ((-not $hProc.HasExited -or -not $cProc.HasExited -or -not $lProc.HasExited) -and (Get-Date) -lt $deadline) {
        Start-Sleep -Milliseconds 250
    }
    foreach ($pr in @($hProc, $cProc, $lProc)) {
        if (-not $pr.HasExited) { Stop-Process -Id $pr.Id -Force -ErrorAction SilentlyContinue } else { $pr.WaitForExit() }
    }

    $hErrBytes = if (Test-Path $hErr) { (Get-Item $hErr).Length } else { 0 }
    $cErrBytes = if (Test-Path $cErr) { (Get-Item $cErr).Length } else { 0 }
    $lErrBytes = if (Test-Path $lErr) { (Get-Item $lErr).Length } else { 0 }

    Write-Host "=== WAVE3 HOST (Exit=$($hProc.ExitCode) STDERR_BYTES=$hErrBytes) ==="
    Get-Content $hOut
    if ($hErrBytes -gt 0) { Write-Host "---STDERR---"; Get-Content $hErr }
    Write-Host "=== WAVE3 CLIENT1 (Exit=$($cProc.ExitCode) STDERR_BYTES=$cErrBytes) ==="
    Get-Content $cOut
    if ($cErrBytes -gt 0) { Write-Host "---STDERR---"; Get-Content $cErr }
    Write-Host "=== WAVE3 LATECLIENT (Exit=$($lProc.ExitCode) STDERR_BYTES=$lErrBytes) ==="
    Get-Content $lOut
    if ($lErrBytes -gt 0) { Write-Host "---STDERR---"; Get-Content $lErr }

    if ($uProc.ExitCode -ne 0 -or $uErrBytes -ne 0 -or
        $hProc.ExitCode -ne 0 -or $hErrBytes -ne 0 -or
        $cProc.ExitCode -ne 0 -or $cErrBytes -ne 0 -or
        $lProc.ExitCode -ne 0 -or $lErrBytes -ne 0) {
        exit 1
    }
    exit 0
}
finally {
    Remove-Item -Path $IsoRoot -Recurse -Force -ErrorAction SilentlyContinue
}
