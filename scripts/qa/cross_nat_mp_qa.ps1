param(
    [string]$OutDir = "$env:TEMP\ustc_r1_nat_qa"
)

$ErrorActionPreference = "Stop"
$RepoRoot = (Resolve-Path "$PSScriptRoot\..\..").Path
$ExePath = Join-Path $RepoRoot "build\USTC_Campus_Combat.exe"
$ProxyScript = Join-Path $RepoRoot "scripts\qa\nat_sim_proxy.py"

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

if (-not (Test-Path $ExePath)) {
    Write-Error "Missing exported Release executable: $ExePath"
    exit 1
}

New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$IsoDir = Join-Path $env:TEMP ("ustc_r1_iso_" + [guid]::NewGuid().ToString("N").Substring(0, 8))
New-Item -ItemType Directory -Force -Path $IsoDir | Out-Null

$CrashDumpDir = Join-Path $env:LOCALAPPDATA "CrashDumps"
$DumpsBefore = if (Test-Path $CrashDumpDir) { (Get-ChildItem $CrashDumpDir -Filter "USTC_Campus_Combat*").Count } else { 0 }

$ProxyStatus = Join-Path $OutDir "nat_proxy_status.json"
$ProxyProc = $null

try {
    # 1. Unit checks (STUN, USTC2-, Virtual-LAN/CGNAT, Signaling) in isolated %TEMP% CWD
    $UnitOut = Join-Path $OutDir "unit"
    New-Item -ItemType Directory -Force -Path $UnitOut | Out-Null
    $uOutLog = Join-Path $UnitOut "stdout.txt"
    $uErrLog = Join-Path $UnitOut "stderr.txt"
    $uProc = Start-Process -FilePath $ExePath -WorkingDirectory $IsoDir -ArgumentList @(
        "--headless", "--qa-script", "res://scripts/qa/cross_nat_mp_qa.gd",
        "--nat-role", "unit", "--qa-out", $UnitOut
    ) -RedirectStandardOutput $uOutLog -RedirectStandardError $uErrLog -PassThru -Wait
    $uErrLen = if (Test-Path $uErrLog) { (Get-Item $uErrLog).Length } else { 0 }
    if ($uProc.ExitCode -ne 0 -or $uErrLen -ne 0) {
        throw "R1 unit QA failed: exit=$($uProc.ExitCode) stderr=$uErrLen bytes"
    }

    # 2. Start Python Cone-NAT simulator + local STUN + local UDP signaling relay
    $ProxyProc = Start-Process -FilePath $PythonExe -WorkingDirectory $IsoDir -ArgumentList @(
        $ProxyScript,
        "--host-local-port", "17777",
        "--host-nat-port", "19001",
        "--client-nat-port", "19002",
        "--stun-port", "13478",
        "--sig-relay-port", "18783",
        "--host-sig-port", "18781",
        "--client-sig-port", "18782",
        "--status-file", $ProxyStatus
    ) -PassThru -WindowStyle Hidden

    Start-Sleep -Seconds 1

    # 3. Launch Dual Isolated Release .exe Host & Client across the Cone-NAT Proxy
    $DualOut = Join-Path $OutDir "dual"
    New-Item -ItemType Directory -Force -Path $DualOut | Out-Null
    $hOut = Join-Path $DualOut "host_stdout.txt"
    $hErr = Join-Path $DualOut "host_stderr.txt"
    $cOut = Join-Path $DualOut "client_stdout.txt"
    $cErr = Join-Path $DualOut "client_stderr.txt"

    $hProc = Start-Process -FilePath $ExePath -WorkingDirectory $IsoDir -ArgumentList @(
        "--windowed", "--win-rect", "20,60,940,540", "--mute",
        "--qa-script", "res://scripts/qa/cross_nat_mp_qa.gd",
        "--nat-role", "host", "--qa-out", $DualOut,
        "--host-local-port", "17777", "--host-nat-port", "19001",
        "--stun-port", "13478", "--sig-relay-port", "18783",
        "--host-sig-port", "18781", "--client-sig-port", "18782"
    ) -RedirectStandardOutput $hOut -RedirectStandardError $hErr -PassThru
    $null = $hProc.Handle

    Start-Sleep -Seconds 6

    $cProc = Start-Process -FilePath $ExePath -WorkingDirectory $IsoDir -ArgumentList @(
        "--windowed", "--win-rect", "970,60,940,540", "--mute",
        "--qa-script", "res://scripts/qa/cross_nat_mp_qa.gd",
        "--nat-role", "client", "--qa-out", $DualOut,
        "--host-local-port", "17777", "--host-nat-port", "19001",
        "--stun-port", "13478", "--sig-relay-port", "18783",
        "--host-sig-port", "18781", "--client-sig-port", "18782"
    ) -RedirectStandardOutput $cOut -RedirectStandardError $cErr -PassThru
    $null = $cProc.Handle

    $deadline = (Get-Date).AddSeconds(120)
    while ((-not $hProc.HasExited -or -not $cProc.HasExited) -and (Get-Date) -lt $deadline) {
        Start-Sleep -Milliseconds 300
    }
    if (-not $hProc.HasExited) { Stop-Process -Id $hProc.Id -Force -ErrorAction SilentlyContinue } else { $hProc.WaitForExit() }
    if (-not $cProc.HasExited) { Stop-Process -Id $cProc.Id -Force -ErrorAction SilentlyContinue } else { $cProc.WaitForExit() }

    $hErrLen = if (Test-Path $hErr) { (Get-Item $hErr).Length } else { 0 }
    $cErrLen = if (Test-Path $cErr) { (Get-Item $cErr).Length } else { 0 }
    $DumpsAfter = if (Test-Path $CrashDumpDir) { (Get-ChildItem $CrashDumpDir -Filter "USTC_Campus_Combat*").Count } else { 0 }
    $NewDumps = $DumpsAfter - $DumpsBefore

    $ProxyJson = if (Test-Path $ProxyStatus) { Get-Content $ProxyStatus -Raw | ConvertFrom-Json } else { $null }
    $PunchedOk = ($ProxyJson -ne $null) -and $ProxyJson.host_punched -and $ProxyJson.client_punched -and ($ProxyJson.host_to_client_forwarded -gt 0) -and ($ProxyJson.client_to_host_forwarded -gt 0)

    Write-Host "R1 QA Summary: HostExit=$($hProc.ExitCode) ClientExit=$($cProc.ExitCode) HostErr=$hErrLen ClientErr=$cErrLen NewDumps=$NewDumps Punched=$PunchedOk"
    if ($hProc.ExitCode -ne 0 -or $cProc.ExitCode -ne 0 -or $hErrLen -ne 0 -or $cErrLen -ne 0 -or $NewDumps -gt 0 -or -not $PunchedOk) {
        exit 1
    }
    exit 0
}
finally {
    if ($ProxyProc -ne $null -and -not $ProxyProc.HasExited) {
        Stop-Process -Id $ProxyProc.Id -Force -ErrorAction SilentlyContinue
    }
    Remove-Item -Path $IsoDir -Recurse -Force -ErrorAction SilentlyContinue
}
