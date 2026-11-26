param(
  [string]$BaseDir = (Split-Path -Parent $PSScriptRoot),
  [switch]$DryRun
)

$ErrorActionPreference = "Stop"
. "$PSScriptRoot\common.ps1"

$asarPath = Find-AntigravityAsar
$exePath = Find-AntigravityExe

if ($DryRun) {
  Write-Host "[DRYRUN] BaseDir=$BaseDir | AsarPath=$asarPath | ExePath=$exePath" -ForegroundColor Cyan
  exit 0
}

Write-Host "Closing Antigravity GUI processes..." -ForegroundColor Yellow
$guiProcs = Get-CimInstance Win32_Process -Filter "Name = 'Antigravity.exe'" -ErrorAction SilentlyContinue | Where-Object {
  $cmd = [string]$_.CommandLine
  $cmd -notlike "*sidecar_sdk*" -and $cmd -notlike "*--import=*" -and $cmd -notlike "*main.mjs*"
}
foreach ($p in $guiProcs) {
  Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue
}
Get-Process -Name "language_server" -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
Start-Sleep -Milliseconds 800

& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot "uninstall.ps1") -BaseDir $BaseDir -AsarPath $asarPath
if ($LASTEXITCODE -ne 0) {
  Write-Host "[FAIL] Restore failed." -ForegroundColor Red
  exit 1
}

if ($exePath -and (Test-Path $exePath)) {
  Write-Host "[OK] Restored official English version. Launching Antigravity..." -ForegroundColor Green
  Start-Process -FilePath $exePath -WorkingDirectory (Split-Path -Parent $exePath) | Out-Null
}
exit 0
