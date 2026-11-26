param(
  [string]$BaseDir = (Join-Path $env:LOCALAPPDATA "AntigravityChineseLocalization"),
  [string]$AsarPath = "",
  [switch]$SkipGitPull,
  [switch]$Deploy
)

$ErrorActionPreference = "Stop"
. "$PSScriptRoot\common.ps1"

$AsarPath = Find-AntigravityAsar -PreferredAsar $AsarPath
if (-not $AsarPath -or -not (Test-Path $AsarPath)) {
  throw "Could not find Antigravity app.asar"
}

$nodeExe = Find-NodeExe
if (-not $nodeExe) {
  throw "Node.js executable not found"
}

$asarBin = Join-Path $BaseDir "tools\node_modules\@electron\asar\bin\asar.mjs"
if (-not (Test-Path $asarBin)) {
  throw "@electron/asar not found at $asarBin"
}

$repoDir = Join-Path $BaseDir "repo"
$workDir = Join-Path $BaseDir "work"
$extractDir = Join-Path $workDir "extracted"
$stagedDir = Join-Path $BaseDir "staged"
$stagedAsar = Join-Path $stagedDir "app.asar"
$stagedMeta = Join-Path $stagedDir "app.asar.meta.json"
$backupsDir = Join-Path $BaseDir "backups"

foreach ($d in @($workDir, $stagedDir, $backupsDir)) {
  if (-not (Test-Path $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
}

# Save backup of official unpatched app.asar if current app.asar is clean
$currentState = Test-AsarPatchState -AsarPath $AsarPath
$currentVer = Get-AsarPackageVersion -AsarPath $AsarPath
$currentHash = (Get-FileHash -Path $AsarPath -Algorithm SHA256).Hash
if (-not $currentState.HasLocalization -and -not $currentState.HasUpdaterHook) {
  $bakFile = Join-Path $backupsDir "app.asar.bak.$currentVer"
  if ($AsarPath -ne $bakFile) {
    Copy-Item -Path $AsarPath -Destination $bakFile -Force
    Write-LocLog -BaseDir $BaseDir -Message "Saved clean backup: $bakFile"
  }
}

# Best-effort fast git pull on untouched repo (8s timeout, non-fatal if offline)
if (-not $SkipGitPull) {
  $gitCmd = Get-Command git -ErrorAction SilentlyContinue
  if ($gitCmd -and (Test-Path (Join-Path $repoDir ".git"))) {
    try {
      $psi = New-Object System.Diagnostics.ProcessStartInfo
      $psi.FileName = $gitCmd.Source
      $psi.Arguments = "-C `"$repoDir`" pull --ff-only"
      $psi.UseShellExecute = $false
      $psi.RedirectStandardOutput = $true
      $psi.RedirectStandardError = $true
      $psi.CreateNoWindow = $true
      $p = [System.Diagnostics.Process]::Start($psi)
      if ($p.WaitForExit(8000)) {
        if ($p.ExitCode -eq 0) {
          Write-LocLog -BaseDir $BaseDir -Message "Updated GitHub repo successfully."
        }
      } else {
        try { $p.Kill() } catch {}
        Write-LocLog -BaseDir $BaseDir -Message "Git pull timed out after 8s; continuing with cached repo."
      }
    } catch {
      Write-LocLog -BaseDir $BaseDir -Message "Git pull skipped: $_"
    }
  }
}

# Sync upstream code & modules into clean work directory (prefers online-synced repo/, falls back to bundled upstream/)
$bundledDir = Join-Path $BaseDir "upstream"
$sourceDir = if (Test-Path (Join-Path $repoDir "localize.js")) {
  $repoDir
} elseif (Test-Path (Join-Path $bundledDir "localize.js")) {
  Write-LocLog -BaseDir $BaseDir -Message "Using bundled upstream dictionary at $bundledDir"
  $bundledDir
} else {
  throw "Localization source not found in $repoDir or $bundledDir"
}

if (Test-Path $workDir) {
  Remove-Item -Path $workDir -Recurse -Force
}
New-Item -ItemType Directory -Path $workDir -Force | Out-Null
$skipNames = @(".git", "extracted", "release-assets", "tests", ".idea", ".vscode", "app.asar.ready")
Get-ChildItem -Path $sourceDir -Force | Where-Object { $skipNames -notcontains $_.Name } | ForEach-Object {
  Copy-Item -Path $_.FullName -Destination $workDir -Recurse -Force
}

Write-LocLog -BaseDir $BaseDir -Message "Extracting $AsarPath (version=$currentVer)..."
& $nodeExe $asarBin extract $AsarPath $extractDir
if ($LASTEXITCODE -ne 0) {
  throw "asar extract failed with code $LASTEXITCODE"
}

Write-LocLog -BaseDir $BaseDir -Message "Applying Antigravity-Chinese-Localization patches..."
& $nodeExe (Join-Path $workDir "localize.js") --apply-only
if ($LASTEXITCODE -ne 0) {
  throw "localize.js --apply-only failed with code $LASTEXITCODE"
}

Write-LocLog -BaseDir $BaseDir -Message "Injecting updater persistence hook and verifying JS syntax..."
& $nodeExe (Join-Path $BaseDir "scripts\inject-hook.js") $extractDir
if ($LASTEXITCODE -ne 0) {
  throw "inject-hook.js failed with code $LASTEXITCODE"
}

$tmpPacked = Join-Path $stagedDir "app.asar.building"
$tmpPackedUnpacked = "$tmpPacked.unpacked"
if (Test-Path $tmpPacked) { Remove-Item -Path $tmpPacked -Force }
if (Test-Path $tmpPackedUnpacked) { Remove-Item -Path $tmpPackedUnpacked -Recurse -Force }

Write-LocLog -BaseDir $BaseDir -Message "Repacking localized app.asar..."
& $nodeExe $asarBin pack $extractDir $tmpPacked --unpack-dir "**/chrome-devtools-mcp"
if ($LASTEXITCODE -ne 0) {
  throw "asar pack failed with code $LASTEXITCODE"
}
if (Test-Path $tmpPackedUnpacked) {
  Remove-Item -Path $tmpPackedUnpacked -Recurse -Force -ErrorAction SilentlyContinue
}

# Validate built archive
$builtState = Test-AsarPatchState -AsarPath $tmpPacked
$builtVer = Get-AsarPackageVersion -AsarPath $tmpPacked
if (-not $builtState.FullyPatched -or $builtVer -eq "unknown") {
  Remove-Item -Path $tmpPacked -Force -ErrorAction SilentlyContinue
  throw "Built app.asar failed validation (FullyPatched=$($builtState.FullyPatched), version=$builtVer)"
}

Move-Item -Path $tmpPacked -Destination $stagedAsar -Force
$stagedHash = (Get-FileHash -Path $stagedAsar -Algorithm SHA256).Hash
$metaObj = @{
  sourceHash = $currentHash
  stagedHash = $stagedHash
  version = $builtVer
  builtAt = (Get-Date).ToString("o")
}
Set-Content -Path $stagedMeta -Value ($metaObj | ConvertTo-Json) -Encoding UTF8

# Clean up extracted work tree to save disk space
if (Test-Path $extractDir) {
  Remove-Item -Path $extractDir -Recurse -Force -ErrorAction SilentlyContinue
}

Write-LocLog -BaseDir $BaseDir -Message "Built verified staged app.asar (version=$builtVer, sourceHash=$currentHash)"

if ($Deploy) {
  $deployed = Deploy-StagedAsar -BaseDir $BaseDir -AsarPath $AsarPath -StagedAsarPath $stagedAsar
  if (-not $deployed) {
    Write-Output "STAGED_WAITING_LOCK"
    exit 2
  }
  Write-Output "DEPLOYED"
  exit 0
}

Write-Output "STAGED_OK"
exit 0
