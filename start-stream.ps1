# ==============================================================================
# DJI Low-Latency Stream Hub - Automated Startup Script
# OS: Windows (PowerShell 5.1+)
#
# USAGE:
#   Normal (auto-detects router mode):
#     .\start-stream.ps1
#
#   Force Router Mode (Huawei B310s - bypasses Hotspot, no UAC needed):
#     .\start-stream.ps1 -RouterMode
#
#   Headless / Antigravity IDE (no browser, no ReadKey wait):
#     .\start-stream.ps1 -RouterMode -Headless
# ==============================================================================

param(
    [switch]$RouterMode,
    [switch]$Headless
)

$OutputEncoding = [System.Text.Encoding]::UTF8
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Clear-Host

Write-Host " +------------------------------------------------------------+" -ForegroundColor Cyan
Write-Host " |              DJI STREAM HUB - ULTRA-LOW LATENCY            |" -ForegroundColor White
Write-Host " |     Huawei B310s Router Mode  |  Local Network Streaming   |" -ForegroundColor Gray
Write-Host " +------------------------------------------------------------+" -ForegroundColor Cyan
Write-Host "   [*] Initializing streaming ecosystem..." -ForegroundColor Gray

# ------------------------------------------------------------------------------
# AUTO-DETECT ROUTER MODE
# If the PC is on a 192.168.8.x subnet (Huawei B310s default), automatically
# enable RouterMode to skip the Windows Hotspot code entirely.
# ------------------------------------------------------------------------------
if (-not $RouterMode) {
    $huaweiCheck = Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object {
        $_.IPAddress -like "192.168.8.*" -and
        $_.IPAddress -notlike "127.*"
    }
    if ($huaweiCheck) {
        $RouterMode = $true
        Write-Host "`n  [AUTO] Huawei B310s subnet (192.168.8.x) detected -- enabling Router Mode." -ForegroundColor Cyan
    }
}

# ------------------------------------------------------------------------------
# 0. HOTSPOT SETUP (Only when NOT in RouterMode)
# ------------------------------------------------------------------------------
if (-not $RouterMode) {
    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

    if ($isAdmin) {
        Write-Host "`n  [Hotspot] Configuring local Wi-Fi network..." -ForegroundColor Cyan
        try {
            [void][Windows.Networking.Connectivity.NetworkInformation, Windows.Networking.Connectivity, ContentType=WindowsRuntime]
            [void][Windows.Networking.NetworkOperators.NetworkOperatorTetheringManager, Windows.Networking.NetworkOperators, ContentType=WindowsRuntime]

            $profile = [Windows.Networking.Connectivity.NetworkInformation]::GetInternetConnectionProfile()
            if ($null -ne $profile) {
                $manager = [Windows.Networking.NetworkOperators.NetworkOperatorTetheringManager]::CreateFromConnectionProfile($profile)
                $config = $manager.GetCurrentAccessPointConfiguration()
                $config.Ssid = "DJI-Stream-Hub"
                $hotspotPassphrase = $env:DJI_HOTSPOT_PASSPHRASE
                if ([string]::IsNullOrWhiteSpace($hotspotPassphrase)) {
                    throw "Set DJI_HOTSPOT_PASSPHRASE in your local environment before enabling Windows Hotspot."
                }
                $config.Passphrase = $hotspotPassphrase
                $asyncOp = $manager.ConfigureAccessPointAsync($config)
                while ($asyncOp.Status -eq "Started" -or $asyncOp.Status -eq 0) { Start-Sleep -Milliseconds 100 }
                Write-Host "     [OK] Wi-Fi set: SSID 'DJI-Stream-Hub' | Password loaded from environment." -ForegroundColor Green

                if ($manager.TetheringOperationalState -ne 1) {
                    $null = $manager.StartTetheringAsync()
                    $attempts = 0
                    while ($manager.TetheringOperationalState -ne 1 -and $attempts -lt 50) {
                        Start-Sleep -Milliseconds 100
                        $attempts++
                    }
                }

                if ($manager.TetheringOperationalState -eq 1) {
                    Write-Host "     [OK] Mobile Hotspot ACTIVE and ready!" -ForegroundColor Green
                } else {
                    Write-Host "     [!!] Hotspot starting up. May take a few seconds..." -ForegroundColor Yellow
                }
            } else {
                Write-Host "     [!!] No active internet connection found to share via Hotspot." -ForegroundColor Yellow
            }
        } catch {
            Write-Host "     [!!] Failed to activate Hotspot: $_" -ForegroundColor Yellow
        }
    } else {
        Write-Host "`n  [TIP] Run as Administrator to auto-configure the Hotspot." -ForegroundColor Gray
    }
} else {
    Write-Host "`n  [OK] Router Mode: Windows Hotspot skipped. Using Huawei B310s network." -ForegroundColor Green
}

# ------------------------------------------------------------------------------
# 1. SMART IP AUTO-DETECTION
#    Priority: 1) Huawei B310s (192.168.8.x)  2) Hotspot (192.168.137.x)
#              3) Wi-Fi  4) Ethernet  5) Fallback
# ------------------------------------------------------------------------------
Write-Host "`n  [1/5] Detecting active network adapters..." -ForegroundColor Gray

$interfaces = Get-NetIPAddress -AddressFamily IPv4 | Where-Object {
    $_.IPAddress -notlike "127.*" -and
    $_.IPAddress -notlike "169.254.*" -and
    $_.InterfaceAlias -notlike "*Loopback*" -and
    $_.InterfaceAlias -notlike "*vEthernet*" -and
    $_.InterfaceAlias -notlike "*WSL*" -and
    $_.InterfaceAlias -notlike "*Virtual*" -and
    $_.InterfaceAlias -notlike "*VPN*" -and
    $_.InterfaceAlias -notlike "*Bluetooth*" -and
    $_.InterfaceAlias -notlike "*Surfshark*" -and
    $_.InterfaceAlias -notlike "*Wi-Fi Direct*" -and
    $_.InterfaceAlias -notlike "*Hotspot*"
}

if ($interfaces.Count -eq 0) {
    Write-Host "`n  [ERROR] No active network adapter found!" -ForegroundColor Red
    if (-not $Headless) { Read-Host "  Press Enter to exit..." }
    exit 1
}

$selectedIp = $null
$selectedInterfaceName = ""

# Priority 1: Huawei B310s subnet (192.168.8.x)
foreach ($if in $interfaces) {
    if ($if.IPAddress -like "192.168.8.*") {
        $selectedIp = $if.IPAddress
        $selectedInterfaceName = $if.InterfaceAlias + " (Huawei B310s Router)"
        break
    }
}

# Priority 2: Windows Hotspot (192.168.137.x)
if ($null -eq $selectedIp) {
    foreach ($if in $interfaces) {
        if ($if.IPAddress -like "192.168.137.*") {
            $selectedIp = $if.IPAddress
            $selectedInterfaceName = $if.InterfaceAlias + " (Windows Hotspot)"
            break
        }
    }
}

# Priority 3: Wi-Fi
if ($null -eq $selectedIp) {
    foreach ($if in $interfaces) {
        if ($if.InterfaceAlias -like "*Wi-Fi*" -or $if.InterfaceAlias -like "*Wireless*" -or $if.InterfaceAlias -like "*WLAN*") {
            $selectedIp = $if.IPAddress
            $selectedInterfaceName = $if.InterfaceAlias + " (Wi-Fi)"
            break
        }
    }
}

# Priority 4: Ethernet
if ($null -eq $selectedIp) {
    foreach ($if in $interfaces) {
        if ($if.InterfaceAlias -like "*Ethernet*" -or $if.InterfaceAlias -like "*LAN*") {
            $selectedIp = $if.IPAddress
            $selectedInterfaceName = $if.InterfaceAlias + " (Ethernet)"
            break
        }
    }
}

# Priority 5: Fallback
if ($null -eq $selectedIp) {
    $selectedIp = $interfaces[0].IPAddress
    $selectedInterfaceName = $interfaces[0].InterfaceAlias + " (Fallback)"
}

Write-Host "     [OK] Interface : $selectedInterfaceName" -ForegroundColor Green
Write-Host "     [OK] IP Address: $selectedIp" -ForegroundColor Green

if ($RouterMode -and $selectedIp -notlike "192.168.8.*") {
    Write-Host "     [!!] Router Mode active but no 192.168.8.x IP detected. Ensure PC is on the Huawei B310s network." -ForegroundColor Yellow
}

# ------------------------------------------------------------------------------
# 2. MEDIAMTX DOWNLOAD AND INSTALLATION
# ------------------------------------------------------------------------------
Write-Host "`n  [2/5] Checking media server (MediaMTX)..." -ForegroundColor Gray
$executableName = "mediamtx.exe"
$zipName = "mediamtx_windows_amd64.zip"

if (Test-Path $executableName) {
    Write-Host "     [OK] MediaMTX located and ready." -ForegroundColor Green
} else {
    Write-Host "     [..] MediaMTX not found. Starting auto-install..." -ForegroundColor Cyan
    $defaultVersion = "v1.9.0"
    $zipUrl = "https://github.com/bluenviron/mediamtx/releases/download/v1.9.0/mediamtx_v1.9.0_windows_amd64.zip"

    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $releaseInfo = Invoke-RestMethod -Uri "https://api.github.com/repos/bluenviron/mediamtx/releases/latest" -UseBasicParsing
        if ($releaseInfo -and $releaseInfo.tag_name) {
            $latestVersion = $releaseInfo.tag_name
            $zipUrl = "https://github.com/bluenviron/mediamtx/releases/download/$latestVersion/mediamtx_${latestVersion}_windows_amd64.zip"
            Write-Host "     -> Latest version: $latestVersion" -ForegroundColor Gray
        }
    } catch {
        Write-Host "     -> GitHub API failed. Using fallback: $defaultVersion" -ForegroundColor Yellow
    }

    try {
        $webClient = New-Object System.Net.WebClient
        $webClient.DownloadFile($zipUrl, $zipName)
        Expand-Archive -Path $zipName -DestinationPath "." -Force
        Remove-Item $zipName -Force
        Write-Host "     [OK] MediaMTX installed successfully!" -ForegroundColor Green
    } catch {
        Write-Host "`n  [CRITICAL ERROR] Failed to download/extract MediaMTX: $_" -ForegroundColor Red
        if (-not $Headless) { Read-Host "  Press Enter to exit..." }
        exit 1
    }
}

# ------------------------------------------------------------------------------
# 3. DYNAMIC SERVER CONFIGURATION
# ------------------------------------------------------------------------------
Write-Host "`n  [3/5] Optimizing streaming parameters..." -ForegroundColor Gray

$templatePath = "mediamtx_template.yml"
$configPath = "mediamtx.yml"

if (Test-Path $templatePath) {
    Copy-Item $templatePath $configPath -Force
    Write-Host "     [OK] Ultra-low latency config applied." -ForegroundColor Green
} else {
    Write-Host "     [!!] mediamtx_template.yml not found. Using native defaults." -ForegroundColor Yellow
}

$timestamp = Get-Date -Format "dd/MM/yyyy HH:mm:ss"
$networkMode = if ($RouterMode) { "router" } else { "hotspot" }
$configJsContent = @"
// Dynamically generated by DJI Stream Hub startup script
// Mode: $networkMode  |  Generated: $timestamp
const STREAM_CONFIG = {
  pcName: "$env:COMPUTERNAME",
  localIp: "$selectedIp",
  networkMode: "$networkMode",
  routerSubnet: "192.168.8.x",
  streamPath: "live/drone",
  rtmpPort: 1935,
  rtspPort: 8554,
  webrtcPort: 8889,
  apiPort: 9997,
  generatedAt: "$timestamp"
};
"@

$configJsContent | Out-File -FilePath "config.js" -Encoding utf8 -Force
Write-Host "     [OK] Dashboard config written for IP: $selectedIp  [Mode: $networkMode]" -ForegroundColor Green

# ------------------------------------------------------------------------------
# 4. SERVER STARTUP
# ------------------------------------------------------------------------------
Write-Host "`n  [4/5] Launching MediaMTX in background..." -ForegroundColor Gray

$portCheck = Get-NetTCPConnection -LocalPort 1935 -ErrorAction SilentlyContinue
if ($portCheck) {
    Write-Host "`n  [..] Port 1935 (RTMP) in use. Attempting to free..." -ForegroundColor Yellow
    $pids = $portCheck.OwningProcess | Select-Object -Unique
    foreach ($targetPid in $pids) {
        if ($targetPid -gt 0) {
            try {
                $proc = Get-Process -Id $targetPid -ErrorAction SilentlyContinue
                if ($proc) {
                    Write-Host "     [..] Killing '$($proc.Name)' (PID: $targetPid)..." -ForegroundColor Gray
                    Stop-Process -Id $targetPid -Force -ErrorAction SilentlyContinue
                }
            } catch {
                Write-Host "     [!!] Failed to kill PID $($targetPid): $_" -ForegroundColor Yellow
            }
        }
    }
    Start-Sleep -Seconds 2
    $portCheckAfter = Get-NetTCPConnection -LocalPort 1935 -ErrorAction SilentlyContinue
    if ($portCheckAfter) {
        Write-Host "`n  [ERROR] Port 1935 still occupied! Kill the process manually and retry." -ForegroundColor Red
        if (-not $Headless) { Read-Host "  Press Enter to exit..." }
        exit 1
    } else {
        Write-Host "     [OK] Port 1935 freed." -ForegroundColor Green
    }
}

try {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = ".\mediamtx.exe"
    $psi.CreateNoWindow = $true
    $psi.UseShellExecute = $false
    $serverProcess = [System.Diagnostics.Process]::Start($psi)

    # Save PID for the stop script
    $serverProcess.Id | Out-File -FilePath "mediamtx.pid" -Encoding ascii -Force

    Write-Host "     [OK] Server active (PID: $($serverProcess.Id) | RTMP: 1935 | WebRTC: 8889 | API: 9997)" -ForegroundColor Green
} catch {
    Write-Host "`n  [CRITICAL ERROR] Failed to start mediamtx.exe: $_" -ForegroundColor Red
    if (-not $Headless) { Read-Host "  Press Enter to exit..." }
    exit 1
}

Start-Sleep -Seconds 1

Write-Host "`n  [5/5] Opening DJI Stream Hub Dashboard..." -ForegroundColor Gray
if (-not $Headless) {
    try {
        Start-Process "dashboard.html"
        Write-Host "     [OK] Dashboard launched in default browser!" -ForegroundColor Green
    } catch {
        Write-Host "     [!!] Could not open automatically. Open 'dashboard.html' manually." -ForegroundColor Yellow
    }
} else {
    Write-Host "     [i] Headless mode: browser launch skipped. Open dashboard.html manually if needed." -ForegroundColor Gray
}

# ------------------------------------------------------------------------------
# 5. CONNECTION SUMMARY
# ------------------------------------------------------------------------------
$rtmpUrl = "rtmp://${selectedIp}:1935/live/drone"
Write-Host ""
Write-Host " +------------------------------------------------------------+" -ForegroundColor Cyan
Write-Host " |                 CONNECTION READY!                          |" -ForegroundColor Green
Write-Host " +------------------------------------------------------------+" -ForegroundColor Cyan
Write-Host " | Mode : $(if ($RouterMode) { 'Huawei B310s Router (192.168.8.x)  ' } else { 'Windows Mobile Hotspot              ' })         |" -ForegroundColor White
Write-Host " | IP   : $selectedIp$('' * [Math]::Max(0, 52 - $selectedIp.Length))|" -ForegroundColor White
Write-Host " +------------------------------------------------------------+" -ForegroundColor Cyan
Write-Host " | RTMP URL for DJI Fly:                                      |" -ForegroundColor White
Write-Host " | $rtmpUrl$('' * [Math]::Max(0, 60 - $rtmpUrl.Length))|" -ForegroundColor Yellow
Write-Host " +------------------------------------------------------------+" -ForegroundColor Cyan
Write-Host " | PID saved to mediamtx.pid | Stop: .\stop-stream.ps1       |" -ForegroundColor Gray
Write-Host " +------------------------------------------------------------+" -ForegroundColor Cyan

if (-not $Headless) {
    Write-Host "`n  Keep this window open while flying. Press ANY KEY to shut down." -ForegroundColor Gray
    $null = $Host.UI.RawUI.ReadKey("NoEcho,IncludeKeyDown")

    Write-Host "`n  Shutting down..." -ForegroundColor Yellow
    try {
        if (-not $serverProcess.HasExited) {
            Stop-Process -Id $serverProcess.Id -Force
            Write-Host "     [OK] MediaMTX stopped." -ForegroundColor Green
        }
    } catch {
        Write-Host "     [OK] Server was already inactive." -ForegroundColor Gray
    }
    if (Test-Path "mediamtx.pid") { Remove-Item "mediamtx.pid" -Force }
    Write-Host "`n  Thanks for flying with DJI Stream Hub!" -ForegroundColor Green
    Start-Sleep -Seconds 2
} else {
    Write-Host "`n  [Headless] Server running in background. Stop with: .\stop-stream.ps1" -ForegroundColor Cyan
}
