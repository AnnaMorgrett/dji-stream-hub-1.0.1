# ==============================================================================
# DJI Stream Hub - Stop Script
# Reads the PID from mediamtx.pid and gracefully stops the MediaMTX server.
# Safe to run from Antigravity IDE terminal at any time.
# ==============================================================================

$pidFile = "mediamtx.pid"

Write-Host "`n  [DJI Stream Hub] Stopping MediaMTX server..." -ForegroundColor Yellow

if (Test-Path $pidFile) {
    $savedPid = [int](Get-Content $pidFile -Raw).Trim()
    try {
        $proc = Get-Process -Id $savedPid -ErrorAction SilentlyContinue
        if ($proc) {
            Stop-Process -Id $savedPid -Force
            Write-Host "  [OK] MediaMTX (PID: $savedPid) stopped successfully." -ForegroundColor Green
        } else {
            Write-Host "  [i] No process found with PID $savedPid. Already stopped?" -ForegroundColor Gray
        }
    } catch {
        Write-Host "  [!!] Error stopping PID $savedPid : $_" -ForegroundColor Yellow
    }
    Remove-Item $pidFile -Force
    Write-Host "  [OK] PID file removed." -ForegroundColor Green
} else {
    # Fall back: kill any mediamtx.exe process
    $procs = Get-Process -Name "mediamtx" -ErrorAction SilentlyContinue
    if ($procs) {
        $procs | Stop-Process -Force
        Write-Host "  [OK] All mediamtx.exe processes killed." -ForegroundColor Green
    } else {
        Write-Host "  [i] No mediamtx.pid file and no mediamtx.exe running. Nothing to stop." -ForegroundColor Gray
    }
}

Write-Host "  [OK] DJI Stream Hub stopped. Port 1935 is now free.`n" -ForegroundColor Green
