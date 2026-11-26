param(
  [string]$BaseDir = (Join-Path $env:LOCALAPPDATA "AntigravityChineseLocalization"),
  [string]$AsarPath = "",
  [switch]$RemoveFiles
)

$ErrorActionPreference = "Stop"
. "$PSScriptRoot\common.ps1"

$TaskName = "AntigravityLocalizationAutoHeal"
try {
  Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue | Out-Null
} catch {}

$setupShortcuts = Join-Path $PSScriptRoot "setup-shortcuts.ps1"
if (Test-Path $setupShortcuts) {
  try {
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $setupShortcuts -BaseDir $BaseDir -Restore | Out-Null
  } catch {}
}

# Stop any waiting self-heal background processes
Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object {
  $_.CommandLine -like "*AntigravityChineseLocalization*self-heal.ps1*" -and $_.ProcessId -ne $PID
} | ForEach-Object {
  Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue
}

$AsarPath = Find-AntigravityAsar -PreferredAsar $AsarPath
if ($AsarPath -and (Test-Path $AsarPath)) {
  $bakPath = Join-Path (Split-Path -Parent $AsarPath) "app.asar.bak"
  if (Test-Path $bakPath) {
    $bakState = Test-AsarPatchState -AsarPath $bakPath
    if (-not $bakState.HasLocalization -and -not $bakState.HasUpdaterHook) {
      if ((Test-TargetAppRunning -AsarPath $AsarPath) -or (Test-FileLocked -Path $AsarPath)) {
        Write-Host "Please close Antigravity first before restoring app.asar.bak." -ForegroundColor Red
        exit 2
      }
      Copy-Item -Path $bakPath -Destination $AsarPath -Force
      Write-Host "Restored official English app.asar from app.asar.bak." -ForegroundColor Green
    } else {
      Write-Host "Warning: app.asar.bak appears patched; skipped restore." -ForegroundColor Yellow
    }
  } else {
    Write-Host "app.asar.bak not found; skipped restore." -ForegroundColor Yellow
  }
}

if ($RemoveFiles -and (Test-Path $BaseDir)) {
  Remove-Item -Path $BaseDir -Recurse -Force -ErrorAction SilentlyContinue
  Write-Host "Removed $BaseDir." -ForegroundColor Green
}
