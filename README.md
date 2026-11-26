# Antigravity 中文汉化持久化套件 (`antigravity-zh-auto-patch`)

面向 **Windows 版 Google Antigravity 2.x** 的中文汉化与**防更新掉汉化**持久化方案，内置上游社区最新完整中文词库源码（同步自 [antigravity-cn-community/Antigravity-Chinese-Localization](https://github.com/antigravity-cn-community/Antigravity-Chinese-Localization)，已适配至 `v2.35.2`），并在此基础上提供**应用内更新拦截重打补丁**与**启动时无感检查**两层防掉汉化机制。

## 核心特性

- **版本更新不掉汉化（实测跨版本通过）**：
  1. **应用内更新钩子 (`runtime/updaterHook.js`)**：在 `dist/main.js` 头部注入轻量钩子拦截 `electron-updater` 的 `BaseUpdater.prototype.install`，通过 GUI 宿主 `wscript.exe` 无窗口分离启动 `repatch-after-update.ps1`。官方 NSIS 更新替换新版 `app.asar` 后自动尝试拉取最新上游词库（离线自动回退内置 `upstream/` 词库），对**新版官方 `app.asar` 原地动态解包注入**（绝不用旧版 `app.asar` 覆盖新版客户端），随后自动拉起中文版客户端。
  2. **打开客户端时静默检查 (`scripts/launch-antigravity.vbs` + `launch-check.js`)**：接管桌面与开始菜单快捷方式（保留原图标），无后台定时轮询、无 Windows Terminal 闪框。平时打开仅耗时几十毫秒检查标记后直接启动；若遇到手动覆盖安装包导致汉化丢失，则在启动前自动静默补回。
- **高覆盖率与内容安全隔离**：覆盖 Web UI（约 5,000 条词典 + 动态规则，隔离代码编辑器/输入框/聊天正文）、原生顶部菜单、系统托盘、原生右键菜单、Passkey / 设备选择弹窗与 Remote SSH 提示。
- **安全构建门禁**：每次打包前通过 `scripts/inject-hook.js` 对 `dist/` 下全部 JS 文件执行 `vm.Script` 语法校验，保留全部 `chrome-devtools-mcp` 解包目录条目，并自动备份每个官方原版 `app.asar.bak.<version>`，支持一键无损还原英文原版。
- **开箱即用，支持离线**：仓库已内置当前最新上游 MIT 词库源码副本（`upstream/`），联网时优先同步最新词库，离线时自动无缝回退内置词库。

## 环境要求

- Windows 10 / 11 + 已安装 Google Antigravity 桌面端
- [Node.js](https://nodejs.org/) >= 18（用于本地 `@electron/asar` 打包与 JS 语法校验）
- 可选：[Git](https://git-scm.com/)（用于后续客户端更新时自动 `git pull` 拉取上游新增词条）

## 快速安装

### 方式一：下载或克隆后一键安装（推荐）

```powershell
git clone https://github.com/xuediner-source/antigravity-zh-auto-patch.git
cd antigravity-zh-auto-patch
powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1
```

也可以直接双击仓库根目录的 **`一键安装汉化.bat`**。

常用安装参数：

```powershell
# 安装完成后自动关闭并重启 Antigravity 立即生效
powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -Restart

# 纯离线安装（跳过联网同步上游仓库，直接使用仓库内置 upstream/ 词库）
powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -Offline

# 如需额外开启每小时一次的后台无窗口兜底计划任务
powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -WithScheduledTask
```

安装后所有运行文件将部署至 `%LOCALAPPDATA%\AntigravityChineseLocalization\`（不会污染原程序目录以外的工作区）：

- **立即应用并重启**：双击 `%LOCALAPPDATA%\AntigravityChineseLocalization\立即重启应用汉化.bat`
- **查看运行日志**：`%LOCALAPPDATA%\AntigravityChineseLocalization\logs\i18n.log`

## 一键还原官方英文 / 卸载

双击 `%LOCALAPPDATA%\AntigravityChineseLocalization\恢复官方英文.bat`，或在关闭 Antigravity 后执行：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\AntigravityChineseLocalization\scripts\uninstall.ps1" -RemoveFiles
```

卸载时会自动：
1. 还原桌面与开始菜单快捷方式回官方原版 `Antigravity.exe`；
2. 清理可能注册的计划任务；
3. 从官方备份 `app.asar.bak` 字节级恢复英文原版客户端。

## 目录结构

```text
├── install.ps1                  # 一键部署安装脚本
├── 一键安装汉化.bat               # Windows 双击安装入口（ASCII + CRLF）
├── 立即重启应用汉化.bat            # 一键关闭主进程、应用汉化并重启
├── 恢复官方英文.bat               # 一键还原英文原版与快捷方式
├── runtime/
│   └── updaterHook.js           # electron-updater 更新拦截钩子
├── scripts/
│   ├── common.ps1               # 路径探测、互斥锁、sidecar 辅进程过滤与原子部署
│   ├── build-patch.ps1          # 动态解包、注入、校验、重打包（支持在线同步与离线回退）
│   ├── inject-hook.js           # 注入更新钩子 + dist/ 全量 JS 语法门禁
│   ├── launch-check.js          # 启动前快速标记校验
│   ├── launch-antigravity.vbs   # 无弹窗启动器
│   ├── repatch-after-update.ps1 # 官方 NSIS 更新后自动重打补丁并重启
│   ├── self-heal.ps1            # 汉化校验与自愈部署
│   ├── setup-shortcuts.ps1      # 桌面与开始菜单快捷方式接管与还原
│   ├── silent-runner.vbs        # GUI 静默参数透传宿主（避免终端闪窗）
│   ├── restart-and-apply.ps1    # 优雅退出并应用汉化
│   ├── restore-english.ps1      # 还原英文原版
│   ├── register-autoheal.ps1    # 可选定时静默计划任务注册脚本
│   └── uninstall.ps1            # 卸载与还原脚本
└── upstream/                    # 内置上游 MIT 词库与注入引擎源码副本
```

## 致谢与许可

- 核心词库与前端/原生菜单翻译注入逻辑基于开源项目 **[antigravity-cn-community/Antigravity-Chinese-Localization](https://github.com/antigravity-cn-community/Antigravity-Chinese-Localization)**（MIT License，详见 [`upstream/LICENSE`](upstream/LICENSE)）。
- 本仓库新增的持久化更新钩子、启动检查器、安装与还原脚本同样采用 **MIT License** 开源（详见 [`LICENSE`](LICENSE)）。
- 本仓库不包含任何 Google Antigravity 官方二进制文件、原版 `app.asar` 或个人配置/日志数据。
