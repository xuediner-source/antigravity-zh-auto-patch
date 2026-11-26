param(
  [string]$BaseDir = (Join-Path $env:LOCALAPPDATA "AntigravityChineseLocalization"),
  [string]$AsarPath = "",
  [switch]$NoWait,
  [switch]$WaitForMutex,
  [switch]$Quiet
)

$ErrorActionPreference = "Stop"
. "$PSScriptRoot\common.ps1"

$AsarPath = Find-AntigravityAsar -PreferredAsar $AsarPath
if (-not $AsarPath -or -not (Test-Path $AsarPath)) {
  exit 0
}

$state = Test-AsarPatchState -AsarPath $AsarPath
if ($state.FullyPatched) {
  exit 0
}

$waitMs = if ($NoWait -or $WaitForMutex) { 15000 } else { 0 }
$mutex = Enter-LocMutex -TimeoutMs $waitMs
if ($null -eq $mutex) {
  exit 0
}

try {
  $state = Test-AsarPatchState -AsarPath $AsarPath
  if ($state.FullyPatched) { exit 0 }

  $stagedAsar = Join-Path $BaseDir "staged\app.asar"
  $stagedMeta = Join-Path $BaseDir "staged\app.asar.meta.json"
  $currentHash = (Get-FileHash -Path $AsarPath -Algorithm SHA256).Hash

  $stagedReady = $false
  if ((Test-Path $stagedAsar) -and (Test-Path $stagedMeta)) {
    try {
      $meta = Get-Content $stagedMeta -Raw | ConvertFrom-Json
      if ($meta.sourceHash -eq $currentHash) {
        $stagedState = Test-AsarPatchState -AsarPath $stagedAsar
        if ($stagedState.FullyPatched) {
          $stagedReady = $true
        }
      }
    } catch {}
  }

  if (-not $stagedReady) {
    Write-LocLog -BaseDir $BaseDir -Message "Unpatched app.asar detected (hash=$currentHash). Building updated localization patch..."
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot "build-patch.ps1") -BaseDir $BaseDir -AsarPath $AsarPath | Out-Null
    if ($LASTEXITCODE -ne 0) {
      throw "build-patch.ps1 failed with code $LASTEXITCODE"
    }
  }

  if ((Test-TargetAppRunning -AsarPath $AsarPath) -or (Test-FileLocked -Path $AsarPath)) {
    if (-not $Quiet) {
      Show-LocToast -BaseDir $BaseDir -SourceHash $currentHash
    }
    if ($NoWait) {
      Write-LocLog -BaseDir $BaseDir -Message "Staged patch is ready; waiting for user to close Antigravity (-NoWait set)."
      exit 0
    }
    Write-LocLog -BaseDir $BaseDir -Message "Staged patch ready; waiting in background for Antigravity exit..."
    Exit-LocMutex -Mutex $mutex
    $mutex = $null

    while ((Test-FileLocked -Path $AsarPath) -or (Test-TargetAppRunning -AsarPath $AsarPath)) {
      Start-Sleep -Milliseconds 200
    }

    $mutex = Enter-LocMutex -TimeoutMs 10000
    if ($null -eq $mutex) { exit 0 }
    $state = Test-AsarPatchState -AsarPath $AsarPath
    if ($state.FullyPatched) { exit 0 }
  }

  if (-not (Test-TargetAppRunning -AsarPath $AsarPath) -and -not (Test-FileLocked -Path $AsarPath)) {
    Deploy-StagedAsar -BaseDir $BaseDir -AsarPath $AsarPath -StagedAsarPath $stagedAsar | Out-Null
  }
} catch {
  Write-LocLog -BaseDir $BaseDir -Message "Self-heal error: $_"
  exit 1
} finally {
  Exit-LocMutex -Mutex $mutex
}
