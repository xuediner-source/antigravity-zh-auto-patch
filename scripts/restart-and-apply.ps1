param(
  [string]$BaseDir = (Split-Path -Parent $PSScriptRoot),
  [switch]$DryRun
)

$ErrorActionPreference = "Stop"
. "$PSScriptRoot\common.ps1"

$asarPath = Find-AntigravityAsar
$exePath = Find-AntigravityExe
if (-not $asarPath -or -not $exePath) {
  Write-Host "[ERROR] Antigravity installation not found." -ForegroundColor Red
  exit 1
}

if ($DryRun) {
  Write-Host "[DRYRUN] BaseDir=$BaseDir | AsarPath=$asarPath | ExePath=$exePath" -ForegroundColor Cyan
  exit 0
}

Write-Host "Closing Antigravity GUI processes..." -ForegroundColor Cyan
$guiProcs = Get-CimInstance Win32_Process -Filter "Name = 'Antigravity.exe'" -ErrorAction SilentlyContinue | Where-Object {
  $cmd = [string]$_.CommandLine
  $cmd -notlike "*sidecar_sdk*" -and $cmd -notlike "*--import=*" -and $cmd -notlike "*main.mjs*"
}

foreach ($p in $guiProcs) {
  try {
    $procObj = Get-Process -Id $p.ProcessId -ErrorAction SilentlyContinue
    if ($procObj -and $procObj.MainWindowHandle -ne [IntPtr]::Zero) {
      $procObj.CloseMainWindow() | Out-Null
    }
  } catch {}
}

$deadline = (Get-Date).AddSeconds(3)
while ((Get-Date) -lt $deadline) {
  if (-not (Test-TargetAppRunning -AsarPath $asarPath) -and -not (Test-FileLocked -Path $asarPath)) {
    break
  }
  Start-Sleep -Milliseconds 200
}

# Force-stop any lingering GUI Antigravity processes
$remaining = Get-CimInstance Win32_Process -Filter "Name = 'Antigravity.exe'" -ErrorAction SilentlyContinue | Where-Object {
  $cmd = [string]$_.CommandLine
  $cmd -notlike "*sidecar_sdk*" -and $cmd -notlike "*--import=*" -and $cmd -notlike "*main.mjs*"
}
foreach ($p in $remaining) {
  Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue
}

# Also stop language_server so the relaunched Antigravity starts cleanly
Get-Process -Name "language_server" -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue

Write-Host "Applying localized app.asar..." -ForegroundColor Cyan
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot "self-heal.ps1") -BaseDir $BaseDir -AsarPath $asarPath -WaitForMutex -Quiet
if ($LASTEXITCODE -ne 0) {
  Write-Host "[FAIL] Failed to apply patch. See $BaseDir\logs\i18n.log" -ForegroundColor Red
  exit 1
}

$state = Test-AsarPatchState -AsarPath $asarPath
if (-not $state.FullyPatched) {
  Write-Host "[FAIL] Patch verification failed after deploy." -ForegroundColor Red
  exit 1
}

Write-Host "[OK] Chinese localization applied! Launching Antigravity..." -ForegroundColor Green
Start-Process -FilePath $exePath -WorkingDirectory (Split-Path -Parent $exePath) | Out-Null
exit 0
