param(
  [string]$BaseDir = (Split-Path -Parent $PSScriptRoot),
  [switch]$Restore
)

$ErrorActionPreference = "Stop"
. "$PSScriptRoot\common.ps1"

$exePath = Find-AntigravityExe
if (-not $exePath) {
  throw "Antigravity.exe not found"
}
$appDir = Split-Path -Parent $exePath
$launcherVbs = Join-Path $BaseDir "scripts\launch-antigravity.vbs"
$backupsDir = Join-Path $BaseDir "backups"
$metaPath = Join-Path $backupsDir "shortcuts.json"

$dirs = @(
  [Environment]::GetFolderPath('Desktop'),
  [Environment]::GetFolderPath('StartMenu'),
  "$env:APPDATA\Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar"
)

$wsh = New-Object -ComObject WScript.Shell

if ($Restore) {
  $saved = @{}
  if (Test-Path $metaPath) {
    try {
      $obj = Get-Content $metaPath -Raw | ConvertFrom-Json
      foreach ($p in $obj.PSObject.Properties) { $saved[$p.Name] = $p.Value }
    } catch {}
  }

  foreach ($d in $dirs) {
    if (-not (Test-Path $d)) { continue }
    Get-ChildItem -Path $d -Recurse -Filter "*.lnk" -ErrorAction SilentlyContinue | ForEach-Object {
      $sc = $wsh.CreateShortcut($_.FullName)
      if ($sc.Arguments -like "*launch-antigravity.vbs*") {
        $orig = $saved[$_.FullName]
        $sc.TargetPath = if ($orig -and $orig.TargetPath) { $orig.TargetPath } else { $exePath }
        $sc.Arguments = if ($orig -and $orig.Arguments) { $orig.Arguments } else { "" }
        $sc.WorkingDirectory = if ($orig -and $orig.WorkingDirectory) { $orig.WorkingDirectory } else { $appDir }
        $sc.IconLocation = "$exePath,0"
        $sc.Save()
        Write-Output "RESTORED_SHORTCUT:$($_.FullName)"
      }
    }
  }
  exit 0
}

if (-not (Test-Path $launcherVbs)) {
  throw "launch-antigravity.vbs not found at $launcherVbs"
}
if (-not (Test-Path $backupsDir)) {
  New-Item -ItemType Directory -Path $backupsDir -Force | Out-Null
}

$savedMap = @{}
if (Test-Path $metaPath) {
  try {
    $obj = Get-Content $metaPath -Raw | ConvertFrom-Json
    foreach ($p in $obj.PSObject.Properties) { $savedMap[$p.Name] = $p.Value }
  } catch {}
}

foreach ($d in $dirs) {
  if (-not (Test-Path $d)) { continue }
  Get-ChildItem -Path $d -Recurse -Filter "*.lnk" -ErrorAction SilentlyContinue | ForEach-Object {
    $sc = $wsh.CreateShortcut($_.FullName)
    $isDirectExe = ($sc.TargetPath -ieq $exePath)
    $isOurWrapper = ($sc.Arguments -like "*launch-antigravity.vbs*")
    if ($isDirectExe -or $isOurWrapper) {
      if ($isDirectExe -and -not $savedMap.ContainsKey($_.FullName)) {
        $savedMap[$_.FullName] = @{
          TargetPath = $sc.TargetPath
          Arguments = $sc.Arguments
          WorkingDirectory = $sc.WorkingDirectory
          IconLocation = $sc.IconLocation
        }
      }
      $origArgs = if ($savedMap.ContainsKey($_.FullName) -and $savedMap[$_.FullName].Arguments) { " " + $savedMap[$_.FullName].Arguments } else { "" }
      $sc.TargetPath = "$env:SystemRoot\System32\wscript.exe"
      $sc.Arguments = "//B //Nologo `"$launcherVbs`"$origArgs"
      $sc.WorkingDirectory = $appDir
      $sc.IconLocation = "$exePath,0"
      $sc.Save()
      Write-Output "PATCHED_SHORTCUT:$($_.FullName)"
    }
  }
}

Set-Content -Path $metaPath -Value ($savedMap | ConvertTo-Json -Depth 4) -Encoding UTF8
