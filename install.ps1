param(
  [string]$BaseDir = (Join-Path $env:LOCALAPPDATA "AntigravityChineseLocalization"),
  [string]$AsarPath = "",
  [switch]$Offline,
  [switch]$Restart,
  [switch]$WithScheduledTask
)

$ErrorActionPreference = "Stop"
$SourceRoot = $PSScriptRoot

Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host "  Antigravity 中文汉化 + 防更新掉汉化持久化安装程序" -ForegroundColor Cyan
Write-Host "==========================================================" -ForegroundColor Cyan

# 1. Deploy scripts, runtime, bundled upstream dictionary & batch launchers
foreach ($sub in @("runtime", "scripts", "upstream", "tools", "backups", "logs", "staged")) {
  $dir = Join-Path $BaseDir $sub
  if (-not (Test-Path $dir)) {
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
  }
}

Copy-Item -Path (Join-Path $SourceRoot "runtime\*") -Destination (Join-Path $BaseDir "runtime") -Recurse -Force
Copy-Item -Path (Join-Path $SourceRoot "scripts\*") -Destination (Join-Path $BaseDir "scripts") -Recurse -Force
if (Test-Path (Join-Path $SourceRoot "upstream")) {
  Copy-Item -Path (Join-Path $SourceRoot "upstream\*") -Destination (Join-Path $BaseDir "upstream") -Recurse -Force
}
foreach ($bat in @("立即重启应用汉化.bat", "恢复官方英文.bat")) {
  $srcBat = Join-Path $SourceRoot $bat
  if (Test-Path $srcBat) {
    Copy-Item -Path $srcBat -Destination (Join-Path $BaseDir $bat) -Force
  }
}

. (Join-Path $BaseDir "scripts\common.ps1")

$nodeExe = Find-NodeExe
if (-not $nodeExe) {
  throw "未检测到 Node.js（需要 Node.js >= 18）。请先从 https://nodejs.org 安装后重试。"
}
$npmCmd = Get-Command npm -ErrorAction SilentlyContinue
$asarBin = Join-Path $BaseDir "tools\node_modules\@electron\asar\bin\asar.mjs"
if (-not (Test-Path $asarBin)) {
  if ($Offline) {
    throw "离线模式下缺少本地打包工具 @electron/asar（位于 $asarBin）。请先联网运行一次安装。"
  }
  if (-not $npmCmd) {
    throw "未检测到 npm，无法安装本地 @electron/asar 工具。"
  }
  Write-Host "[1/4] 正在本地安装 @electron/asar（仅首次需要，后续可离线使用）..." -ForegroundColor Cyan
  $toolsDir = Join-Path $BaseDir "tools"
  Set-Content -Path (Join-Path $toolsDir "package.json") -Value '{"name":"antigravity-i18n-tools","private":true,"dependencies":{"@electron/asar":"^4.3.2"}}' -Encoding UTF8
  & $npmCmd.Source --prefix $toolsDir install --no-audit --no-fund
  if ($LASTEXITCODE -ne 0 -or -not (Test-Path $asarBin)) {
    throw "安装 @electron/asar 失败。"
  }
}

# 2. Best-effort clone upstream repo for automatic future dictionary sync (falls back to bundled upstream/ if offline)
$repoDir = Join-Path $BaseDir "repo"
if (-not $Offline -and -not (Test-Path (Join-Path $repoDir ".git"))) {
  $gitCmd = Get-Command git -ErrorAction SilentlyContinue
  if ($gitCmd) {
    Write-Host "[2/4] 正在同步上游最新汉化词库仓库（如网络不可达将自动使用内置词库）..." -ForegroundColor Cyan
    try {
      & $gitCmd.Source clone --depth 1 https://github.com/antigravity-cn-community/Antigravity-Chinese-Localization.git $repoDir 2>$null
      if ($LASTEXITCODE -ne 0) {
        if (Test-Path $repoDir) { Remove-Item -Path $repoDir -Recurse -Force -ErrorAction SilentlyContinue }
        Write-Host "      未能连接 GitHub，将直接使用内置词库副本（upstream/）。" -ForegroundColor Yellow
      }
    } catch {
      if (Test-Path $repoDir) { Remove-Item -Path $repoDir -Recurse -Force -ErrorAction SilentlyContinue }
      Write-Host "      未能连接 GitHub，将直接使用内置词库副本（upstream/）。" -ForegroundColor Yellow
    }
  } else {
    Write-Host "[2/4] 未检测到 git，直接使用内置词库副本（upstream/）。" -ForegroundColor Yellow
  }
}

# 3. Build & validate localized app.asar
$targetAsar = Find-AntigravityAsar -PreferredAsar $AsarPath
if (-not $targetAsar) {
  throw "未检测到本机 Antigravity 安装目录（默认位于 %LOCALAPPDATA%\Programs\antigravity）。"
}

Write-Host "[3/4] 正在解包、注入汉化与更新钩子并执行全量 JS 语法校验..." -ForegroundColor Cyan
$buildArgs = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", (Join-Path $BaseDir "scripts\build-patch.ps1"), "-BaseDir", $BaseDir, "-AsarPath", $targetAsar)
if ($Offline) { $buildArgs += "-SkipGitPull" }
& powershell.exe @buildArgs
if ($LASTEXITCODE -ne 0) {
  throw "汉化包构建失败，请检查日志：$BaseDir\logs\i18n.log"
}

# 4. Configure launch-time check shortcuts (+ optional scheduled task)
Write-Host "[4/4] 正在配置启动时静默检查快捷方式..." -ForegroundColor Cyan
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $BaseDir "scripts\setup-shortcuts.ps1") -BaseDir $BaseDir | Out-Null

if ($WithScheduledTask) {
  & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $BaseDir "scripts\register-autoheal.ps1") -BaseDir $BaseDir | Out-Null
  Write-Host "      已额外启用定时静默兜底计划任务。" -ForegroundColor Green
}

# Deploy immediately if Antigravity GUI is not running; otherwise restart or prompt
if (-not (Test-TargetAppRunning -AsarPath $targetAsar) -and -not (Test-FileLocked -Path $targetAsar)) {
  Deploy-StagedAsar -BaseDir $BaseDir -AsarPath $targetAsar -StagedAsarPath (Join-Path $BaseDir "staged\app.asar") | Out-Null
  Write-Host "`n[成功] Antigravity 中文汉化已安装并直接生效！现在打开 Antigravity 即可看到中文界面。" -ForegroundColor Green
} elseif ($Restart) {
  Write-Host "`n正在重启 Antigravity 以应用中文汉化..." -ForegroundColor Yellow
  & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $BaseDir "scripts\restart-and-apply.ps1") -BaseDir $BaseDir
} else {
  Write-Host "`n[就绪] 中文汉化包已构建并校验通过！" -ForegroundColor Green
  Write-Host "由于 Antigravity 当前正在运行，请任选其一使其立即生效：" -ForegroundColor Yellow
  Write-Host "  1. 右键系统托盘退出 Antigravity 后，点击桌面或开始菜单图标重新打开（启动器会自动替换）；" -ForegroundColor White
  Write-Host "  2. 直接双击或运行：$BaseDir\立即重启应用汉化.bat" -ForegroundColor White
}
