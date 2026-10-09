# ==============================================================================
# DJI Stream Hub - Pre-Flight Network Check
# Tests that port 1935 is open, MediaMTX is reachable, and the Huawei B310s
# subnet (192.168.8.x) is active before launching a flight session.
#
# Usage:
#   .\preflight-check.ps1
#   .\preflight-check.ps1 -TargetIp 192.168.8.100    # test from phone perspective
# ==============================================================================

param(
    [string]$TargetIp = ""  # Optional: IP of THIS PC as seen from the drone phone
)

$OutputEncoding = [System.Text.Encoding]::UTF8
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

Write-Host ""
Write-Host " +------------------------------------------------------------+" -ForegroundColor Cyan
Write-Host " |          DJI STREAM HUB - PRE-FLIGHT CHECK                |" -ForegroundColor White
Write-Host " +------------------------------------------------------------+" -ForegroundColor Cyan
Write-Host ""

$pass = 0
$fail = 0

function Test-Step {
    param([string]$Label, [scriptblock]$Check)
    Write-Host "  [ ] $Label" -NoNewline -ForegroundColor Gray
    try {
        $result = & $Check
        if ($result) {
            Write-Host "`r  [OK] $Label" -ForegroundColor Green
            return $true
        } else {
            Write-Host "`r  [FAIL] $Label" -ForegroundColor Red
            return $false
        }
    } catch {
        Write-Host "`r  [FAIL] $Label  -> $_" -ForegroundColor Red
        return $false
    }
}

# ------------------------------------------------------------------
# CHECK 1: Huawei B310s subnet presence
# ------------------------------------------------------------------
$huaweiIp = $null
$r = Test-Step "Huawei B310s subnet (192.168.8.x) detected" {
    $found = Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object {
        $_.IPAddress -like "192.168.8.*" -and $_.IPAddress -notlike "127.*"
    }
    if ($found) { $script:huaweiIp = $found[0].IPAddress; return $true }
    return $false
}
if ($r) { $pass++ } else { $fail++ }

if ($huaweiIp) {
    Write-Host "       -> PC IP on Huawei network: $huaweiIp" -ForegroundColor Gray
} else {
    Write-Host "       -> HINT: Connect this PC to the Huawei B310s Wi-Fi or LAN port." -ForegroundColor Yellow
}

# ------------------------------------------------------------------
# CHECK 2: No ghost process on port 1935
# ------------------------------------------------------------------
$r = Test-Step "Port 1935 (RTMP) is free" {
    $conn = Get-NetTCPConnection -LocalPort 1935 -ErrorAction SilentlyContinue
    return ($null -eq $conn)
}
if ($r) { $pass++ } else {
    $fail++
    $blocking = Get-NetTCPConnection -LocalPort 1935 -ErrorAction SilentlyContinue
    if ($blocking) {
        $pid1935 = $blocking[0].OwningProcess
        $pname = (Get-Process -Id $pid1935 -ErrorAction SilentlyContinue).Name
        Write-Host "       -> Port blocked by: $pname (PID $pid1935). Run: Stop-Process -Id $pid1935 -Force" -ForegroundColor Yellow
    }
}

# ------------------------------------------------------------------
# CHECK 3: mediamtx.exe present in current folder
# ------------------------------------------------------------------
$r = Test-Step "mediamtx.exe present in current directory" {
    return (Test-Path ".\mediamtx.exe")
}
if ($r) { $pass++ } else {
    $fail++
    Write-Host "       -> Run .\start-stream.ps1 to auto-download MediaMTX." -ForegroundColor Yellow
}

# ------------------------------------------------------------------
# CHECK 4: MediaMTX API reachable (only if server is running)
# ------------------------------------------------------------------
$serverRunning = (Get-Process -Name "mediamtx" -ErrorAction SilentlyContinue) -ne $null
if ($serverRunning) {
    $r = Test-Step "MediaMTX API reachable at :9997" {
        try {
            $resp = Invoke-WebRequest -Uri "http://127.0.0.1:9997/v3/paths/list" -UseBasicParsing -TimeoutSec 3
            return ($resp.StatusCode -eq 200)
        } catch { return $false }
    }
    if ($r) { $pass++ } else { $fail++ }

    # Check if live/drone path has an active publisher
    $r = Test-Step "RTMP stream path 'live/drone' has active publisher" {
        try {
            $resp = Invoke-RestMethod -Uri "http://127.0.0.1:9997/v3/paths/get/live%2Fdrone" -UseBasicParsing -TimeoutSec 3
            return ($resp.ready -eq $true)
        } catch { return $false }
    }
    if ($r) { $pass++ } else {
        $fail++
        Write-Host "       -> Stream not yet active. Start transmitting from DJI Fly." -ForegroundColor Yellow
    }
} else {
    Write-Host "  [--] MediaMTX API check skipped (server not running yet)" -ForegroundColor Gray
    Write-Host "  [--] Stream path check skipped (server not running yet)" -ForegroundColor Gray
}

# ------------------------------------------------------------------
# CHECK 5: Windows Firewall — port 1935 rule
# ------------------------------------------------------------------
$r = Test-Step "Windows Firewall allows inbound port 1935 (RTMP)" {
    $rules = Get-NetFirewallRule -ErrorAction SilentlyContinue | Where-Object {
        $_.Enabled -eq "True" -and $_.Direction -eq "Inbound" -and $_.Action -eq "Allow"
    }
    foreach ($rule in $rules) {
        try {
            $portFilter = $rule | Get-NetFirewallPortFilter -ErrorAction SilentlyContinue
            if ($portFilter -and ($portFilter.LocalPort -contains "1935" -or $portFilter.LocalPort -contains "Any")) {
                return $true
            }
        } catch {}
    }
    return $false
}
if ($r) { $pass++ } else {
    $fail++
    Write-Host "       -> Add rule: netsh advfirewall firewall add rule name=`"DJI-RTMP`" protocol=TCP dir=in localport=1935 action=allow" -ForegroundColor Yellow
}

# ------------------------------------------------------------------
# OPTIONAL: TCP port probe from this machine to itself on 1935
# ------------------------------------------------------------------
if ($serverRunning) {
    $r = Test-Step "TCP connection to 127.0.0.1:1935 (self-test)" {
        try {
            $tcp = New-Object System.Net.Sockets.TcpClient
            $tcp.Connect("127.0.0.1", 1935)
            $tcp.Close()
            return $true
        } catch { return $false }
    }
    if ($r) { $pass++ } else { $fail++ }
}

# ------------------------------------------------------------------
# SUMMARY
# ------------------------------------------------------------------
Write-Host ""
Write-Host " +------------------------------------------------------------+" -ForegroundColor Cyan
$total = $pass + $fail
if ($fail -eq 0) {
    Write-Host " |  RESULT: ALL $pass/$total CHECKS PASSED  -- Ready to fly!         |" -ForegroundColor Green
} else {
    Write-Host " |  RESULT: $pass passed, $fail FAILED out of $total checks.               |" -ForegroundColor Yellow
    Write-Host " |  Fix the issues above before starting the drone stream.   |" -ForegroundColor Yellow
}
Write-Host " +------------------------------------------------------------+" -ForegroundColor Cyan

if ($huaweiIp) {
    Write-Host "`n  RTMP URL to enter in DJI Fly:" -ForegroundColor White
    Write-Host "  rtmp://${huaweiIp}:1935/live/drone" -ForegroundColor Yellow
    Write-Host ""
}
