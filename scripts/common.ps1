Set-StrictMode -Version Latest

$script:LocMarker = "// Antigravity 2.0 Chinese Localization Engine"
$script:HookMarker = "/* @antigravity-cn-updater-hook */"

function Get-DefaultBaseDir {
  return Join-Path $env:LOCALAPPDATA "AntigravityChineseLocalization"
}

function Find-AntigravityExe {
  param([string]$PreferredExe = "")
  if ($PreferredExe -and (Test-Path $PreferredExe)) { return $PreferredExe }

  $candidates = @(
    (Join-Path $env:LOCALAPPDATA "Programs\antigravity\Antigravity.exe"),
    (Join-Path $env:LOCALAPPDATA "Programs\Antigravity\Antigravity.exe"),
    (Join-Path $env:ProgramFiles "Antigravity\Antigravity.exe"),
    (Join-Path ${env:ProgramFiles(x86)} "Antigravity\Antigravity.exe")
  )
  foreach ($c in $candidates) {
    if ($c -and (Test-Path $c)) { return $c }
  }

  $proc = Get-Process -Name "Antigravity" -ErrorAction SilentlyContinue | Where-Object { $_.Path } | Select-Object -First 1
  if ($proc -and $proc.Path -and (Test-Path $proc.Path)) {
    return $proc.Path
  }
  return $null
}

function Find-AntigravityAsar {
  param([string]$PreferredAsar = "")
  if ($PreferredAsar -and (Test-Path $PreferredAsar)) { return $PreferredAsar }

  $exe = Find-AntigravityExe
  if ($exe) {
    $asar = Join-Path (Split-Path -Parent $exe) "resources\app.asar"
    if (Test-Path $asar) { return $asar }
  }

  $fallback = Join-Path $env:LOCALAPPDATA "Programs\antigravity\resources\app.asar"
  if (Test-Path $fallback) { return $fallback }
  return $null
}

function Write-LocLog {
  param(
    [string]$BaseDir,
    [string]$Message
  )
  try {
    $logDir = Join-Path $BaseDir "logs"
    if (-not (Test-Path $logDir)) {
      New-Item -ItemType Directory -Path $logDir -Force | Out-Null
    }
    $line = "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] $Message"
    Add-Content -Path (Join-Path $logDir "i18n.log") -Value $line -Encoding UTF8
  } catch {}
}

function Enter-LocMutex {
  param(
    [string]$Name = "Local\AntigravityChineseLocalizationHeal",
    [int]$TimeoutMs = 0
  )
  $createdNew = $false
  $mutex = New-Object System.Threading.Mutex($false, $Name, [ref]$createdNew)
  try {
    $acquired = $mutex.WaitOne($TimeoutMs, $false)
  } catch [System.Threading.AbandonedMutexException] {
    $acquired = $true
  }
  if (-not $acquired) {
    $mutex.Dispose()
    return $null
  }
  return $mutex
}

function Exit-LocMutex {
  param($Mutex)
  if ($null -ne $Mutex) {
    try { $Mutex.ReleaseMutex() } catch {}
    try { $Mutex.Dispose() } catch {}
  }
}

function Test-FileLocked {
  param([string]$Path)
  if (-not (Test-Path $Path)) { return $false }
  try {
    $stream = [System.IO.File]::Open($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
    $stream.Close()
    $stream.Dispose()
    return $false
  } catch {
    return $true
  }
}

function Test-TargetAppRunning {
  param([string]$AsarPath)
  $appDir = Split-Path -Parent (Split-Path -Parent $AsarPath)
  $exePath = Join-Path $appDir "Antigravity.exe"
  $procs = Get-CimInstance Win32_Process -Filter "Name = 'Antigravity.exe'" -ErrorAction SilentlyContinue
  if (-not $procs) { return $false }
  foreach ($p in $procs) {
    try {
      $cmd = [string]$p.CommandLine
      # Ignore ELECTRON_RUN_AS_NODE sidecar/CLI workers (e.g. agy-node.cmd / sidecar_sdk)
      if ($cmd -like "*sidecar_sdk*" -or $cmd -like "*--import=*" -or $cmd -like "*main.mjs*") {
        continue
      }
      if (-not $p.ExecutablePath -or $p.ExecutablePath -ieq $exePath) {
        return $true
      }
    } catch {
      return $true
    }
  }
  return $false
}

function Test-AsarPatchState {
  param([string]$AsarPath)
  if (-not $AsarPath -or -not (Test-Path $AsarPath)) {
    return @{ Exists = $false; HasLocalization = $false; HasUpdaterHook = $false; FullyPatched = $false }
  }
  try {
    $fs = [System.IO.File]::Open($AsarPath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
    try {
      $bytes = New-Object byte[] $fs.Length
      $offset = 0
      while ($offset -lt $bytes.Length) {
        $read = $fs.Read($bytes, $offset, $bytes.Length - $offset)
        if ($read -le 0) { break }
        $offset += $read
      }
    } finally {
      $fs.Close()
    }
    $text = [System.Text.Encoding]::UTF8.GetString($bytes)
    $hasLoc = $text.Contains($script:LocMarker)
    $hasHook = $text.Contains($script:HookMarker)
    return @{
      Exists = $true
      HasLocalization = $hasLoc
      HasUpdaterHook = $hasHook
      FullyPatched = ($hasLoc -and $hasHook)
    }
  } catch {
    return @{ Exists = $true; HasLocalization = $false; HasUpdaterHook = $false; FullyPatched = $false }
  }
}

function Find-NodeExe {
  $cmd = Get-Command node -ErrorAction SilentlyContinue
  if ($cmd -and $cmd.Source -and (Test-Path $cmd.Source)) { return $cmd.Source }
  $candidates = @(
    (Join-Path $env:ProgramFiles "nodejs\node.exe"),
    (Join-Path $env:LOCALAPPDATA "Programs\nodejs\node.exe"),
    (Join-Path $env:USERPROFILE ".volta\bin\node.exe")
  )
  if ($env:NVM_SYMLINK) {
    $candidates += (Join-Path $env:NVM_SYMLINK "node.exe")
  }
  foreach ($p in $candidates) {
    if ($p -and (Test-Path $p)) { return $p }
  }
  return $null
}

function Get-AsarPackageVersion {
  param([string]$AsarPath)
  try {
    $nodeExe = Find-NodeExe
    if (-not $nodeExe) { return "unknown" }
    $js = "const fs=require('fs');const b=fs.readFileSync(process.argv[1]);const u=b.readUInt32LE(4);const l=b.readUInt32LE(12);const h=JSON.parse(b.subarray(16,16+l).toString('utf8'));const p=h.files['package.json'];if(!p)process.exit(1);const s=8+u+Number(p.offset);console.log(JSON.parse(b.subarray(s,s+p.size).toString('utf8')).version||'unknown');"
    $ver = & $nodeExe -e $js $AsarPath 2>$null
    if ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace($ver)) {
      return $ver.Trim()
    }
  } catch {}
  return "unknown"
}

function Show-LocToast {
  param(
    [string]$BaseDir,
    [string]$SourceHash = "",
    [string]$Title = "",
    [string]$Body = ""
  )
  try {
    $toastStateFile = Join-Path $BaseDir "logs\last_toast_hash.txt"
    if ($SourceHash -and (Test-Path $toastStateFile)) {
      $last = (Get-Content $toastStateFile -Raw -ErrorAction SilentlyContinue).Trim()
      if ($last -eq $SourceHash) { return }
    }
    if ([string]::IsNullOrEmpty($Title)) {
      $Title = [System.Text.RegularExpressions.Regex]::Unescape("Antigravity \u6c49\u5316\u5b88\u62a4")
    }
    if ([string]::IsNullOrEmpty($Body)) {
      $Body = [System.Text.RegularExpressions.Regex]::Unescape("Antigravity \u5df2\u66f4\u65b0\uff0c\u5173\u95ed\u5e76\u91cd\u65b0\u6253\u5f00\u540e\u5c06\u81ea\u52a8\u6062\u590d\u4e2d\u6587\u754c\u9762")
    }
    [Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime] | Out-Null
    [Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime] | Out-Null
    $xmlStr = "<toast><visual><binding template='ToastGeneric'><text>$([System.Security.SecurityElement]::Escape($Title))</text><text>$([System.Security.SecurityElement]::Escape($Body))</text></binding></visual></toast>"
    $doc = New-Object Windows.Data.Xml.Dom.XmlDocument
    $doc.LoadXml($xmlStr)
    $toast = New-Object Windows.UI.Notifications.ToastNotification $doc
    $appId = "{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\WindowsPowerShell\v1.0\powershell.exe"
    [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($appId).Show($toast)
    if ($SourceHash) {
      $logDir = Join-Path $BaseDir "logs"
      if (-not (Test-Path $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }
      Set-Content -Path $toastStateFile -Value $SourceHash -Encoding UTF8
    }
  } catch {
    Write-LocLog -BaseDir $BaseDir -Message "Toast fallback: $Title - $Body"
  }
}

function Deploy-StagedAsar {
  param(
    [string]$BaseDir,
    [string]$AsarPath,
    [string]$StagedAsarPath
  )
  if (-not (Test-Path $StagedAsarPath)) {
    throw "Staged ASAR not found: $StagedAsarPath"
  }
  if ((Test-TargetAppRunning -AsarPath $AsarPath) -or (Test-FileLocked -Path $AsarPath)) {
    return $false
  }

  $resDir = Split-Path -Parent $AsarPath
  $bakPath = Join-Path $resDir "app.asar.bak"
  $state = Test-AsarPatchState -AsarPath $AsarPath
  if (-not $state.HasLocalization -and -not $state.HasUpdaterHook) {
    Copy-Item -Path $AsarPath -Destination $bakPath -Force
    $ver = Get-AsarPackageVersion -AsarPath $AsarPath
    $verBakDir = Join-Path $BaseDir "backups"
    if (-not (Test-Path $verBakDir)) { New-Item -ItemType Directory -Path $verBakDir -Force | Out-Null }
    Copy-Item -Path $AsarPath -Destination (Join-Path $verBakDir "app.asar.bak.$ver") -Force
  }

  $tmpTarget = Join-Path $resDir (".app.asar.stage." + [Guid]::NewGuid().ToString("N"))
  try {
    Copy-Item -Path $StagedAsarPath -Destination $tmpTarget -Force
    $srcHash = (Get-FileHash -Path $StagedAsarPath -Algorithm SHA256).Hash
    $tmpHash = (Get-FileHash -Path $tmpTarget -Algorithm SHA256).Hash
    if ($srcHash -ne $tmpHash) {
      throw "Staged copy SHA256 mismatch"
    }
    Move-Item -Path $tmpTarget -Destination $AsarPath -Force
    Write-LocLog -BaseDir $BaseDir -Message "Deployed localized app.asar to $AsarPath (sha256=$srcHash)"
    return $true
  } catch {
    if (Test-Path $tmpTarget) { Remove-Item -Path $tmpTarget -Force -ErrorAction SilentlyContinue }
    throw
  }
}
