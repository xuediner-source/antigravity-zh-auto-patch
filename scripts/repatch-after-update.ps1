param(
  [int]$OldPid = 0,
  [string]$AsarPath = "",
  [string]$ExePath = "",
  [string]$OldHash = "",
  [string]$Relaunch = "0",
  [string]$BaseDir = (Join-Path $env:LOCALAPPDATA "AntigravityChineseLocalization"),
  [int]$MaxWaitSeconds = 300
)

$ErrorActionPreference = "Stop"
. "$PSScriptRoot\common.ps1"

$AsarPath = Find-AntigravityAsar -PreferredAsar $AsarPath
$ExePath = Find-AntigravityExe -PreferredExe $ExePath

$mutex = Enter-LocMutex -TimeoutMs ($MaxWaitSeconds * 1000)
if ($null -eq $mutex) {
  Write-LocLog -BaseDir $BaseDir -Message "Repatch bridge timed out waiting for mutex."
  exit 1
}

try {
  Write-LocLog -BaseDir $BaseDir -Message "Repatch bridge started (OldPid=$OldPid, Relaunch=$Relaunch)."
  $deadline = (Get-Date).AddSeconds($MaxWaitSeconds)

  if ($OldPid -gt 0) {
    while ((Get-Date) -lt $deadline) {
      $proc = Get-Process -Id $OldPid -ErrorAction SilentlyContinue
      if ($null -eq $proc) { break }
      Start-Sleep -Milliseconds 300
    }
  }

  # Wait for NSIS installer to finish updating and releasing app.asar
  while ((Get-Date) -lt $deadline) {
    if ($AsarPath -and (Test-Path $AsarPath) -and -not (Test-FileLocked -Path $AsarPath)) {
      $curHash = (Get-FileHash -Path $AsarPath -Algorithm SHA256 -ErrorAction SilentlyContinue).Hash
      $state = Test-AsarPatchState -AsarPath $AsarPath
      if (-not $state.FullyPatched -or ($OldHash -and $curHash -and $curHash -ne $OldHash)) {
        break
      }
    }
    Start-Sleep -Milliseconds 400
  }

  # Allow NSIS to finish replacing sibling files
  Start-Sleep -Milliseconds 1000

  if (-not $AsarPath -or -not (Test-Path $AsarPath)) {
    Write-LocLog -BaseDir $BaseDir -Message "app.asar missing after update wait: $AsarPath"
    exit 1
  }

  $state = Test-AsarPatchState -AsarPath $AsarPath
  if (-not $state.FullyPatched) {
    if ((Test-TargetAppRunning -AsarPath $AsarPath) -or (Test-FileLocked -Path $AsarPath)) {
      Write-LocLog -BaseDir $BaseDir -Message "Antigravity running during repatch; building staged patch and waiting for exit."
      & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot "build-patch.ps1") -BaseDir $BaseDir -AsarPath $AsarPath | Out-Null
      if ($LASTEXITCODE -ne 0) {
        throw "build-patch.ps1 failed with exit code $LASTEXITCODE"
      }
      Show-LocToast -BaseDir $BaseDir
      while ((Test-TargetAppRunning -AsarPath $AsarPath) -or (Test-FileLocked -Path $AsarPath)) {
        Start-Sleep -Milliseconds 500
      }
      Deploy-StagedAsar -BaseDir $BaseDir -AsarPath $AsarPath -StagedAsarPath (Join-Path $BaseDir "staged\app.asar") | Out-Null
    } else {
      & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot "build-patch.ps1") -BaseDir $BaseDir -AsarPath $AsarPath -Deploy | Out-Null
      if ($LASTEXITCODE -ne 0) {
        throw "build-patch.ps1 -Deploy failed with exit code $LASTEXITCODE"
      }
    }
  }

  $setupShortcuts = Join-Path $PSScriptRoot "setup-shortcuts.ps1"
  if (Test-Path $setupShortcuts) {
    try {
      & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $setupShortcuts -BaseDir $BaseDir | Out-Null
    } catch {}
  }

  if ($Relaunch -eq "1" -and $ExePath -and (Test-Path $ExePath) -and -not (Test-TargetAppRunning -AsarPath $AsarPath)) {
    Write-LocLog -BaseDir $BaseDir -Message "Relaunching localized Antigravity: $ExePath"
    Start-Process -FilePath $ExePath -WorkingDirectory (Split-Path -Parent $ExePath) | Out-Null
  }
} catch {
  Write-LocLog -BaseDir $BaseDir -Message "Repatch bridge error: $_"
  exit 1
} finally {
  Exit-LocMutex -Mutex $mutex
}
