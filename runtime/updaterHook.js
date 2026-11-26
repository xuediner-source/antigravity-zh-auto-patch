'use strict';

const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const Module = require('module');
const { spawn } = require('child_process');

function getRawFs() {
  try {
    return require('original-fs');
  } catch {
    return fs;
  }
}

function sha256File(filePath) {
  try {
    const rawFs = getRawFs();
    if (!filePath || !rawFs.existsSync(filePath)) return '';
    return crypto.createHash('sha256').update(rawFs.readFileSync(filePath)).digest('hex');
  } catch {
    return '';
  }
}

function getBaseDir() {
  const localAppData = process.env.LOCALAPPDATA || path.join(require('os').homedir(), 'AppData', 'Local');
  return path.join(localAppData, 'AntigravityChineseLocalization');
}

function appendHookLog(baseDir, message) {
  if (!baseDir) return;
  try {
    const logDir = path.join(baseDir, 'logs');
    fs.mkdirSync(logDir, { recursive: true });
    const now = new Date();
    const pad = (n) => String(n).padStart(2, '0');
    const ts = `${now.getFullYear()}-${pad(now.getMonth() + 1)}-${pad(now.getDate())} ${pad(now.getHours())}:${pad(now.getMinutes())}:${pad(now.getSeconds())}`;
    fs.appendFileSync(path.join(logDir, 'i18n.log'), `[${ts}] ${message}\r\n`, 'utf8');
  } catch {
    // Logging errors must never interfere with updater execution.
  }
}

function patchBaseUpdaterClass(BaseUpdater, options) {
  if (!BaseUpdater || !BaseUpdater.prototype || BaseUpdater.prototype.__agyCnUpdaterHooked) {
    return false;
  }
  BaseUpdater.prototype.__agyCnUpdaterHooked = true;

  const origInstall = BaseUpdater.prototype.install;
  if (typeof origInstall !== 'function') return false;

  const baseDir = options.baseDir || getBaseDir();
  const asarPath = options.asarPath;
  const exePath = options.exePath || process.execPath;

  BaseUpdater.prototype.install = function wrappedInstall(isSilent = false, isForceRunAfter = false) {
    if (this.quitAndInstallCalled || !this.installerPath) {
      return origInstall.call(this, isSilent, isForceRunAfter);
    }

    const shouldRelaunch = Boolean(isForceRunAfter || !isSilent);
    if (!this.__agyCnBridgeSpawned && process.platform === 'win32') {
      const scriptPath = path.join(baseDir, 'scripts', 'repatch-after-update.ps1');
      const vbsPath = path.join(baseDir, 'scripts', 'silent-runner.vbs');
      if (fs.existsSync(scriptPath)) {
        this.__agyCnBridgeSpawned = true;
        const oldHash = sha256File(asarPath);
        const wscriptExe = process.env.SystemRoot
          ? path.join(process.env.SystemRoot, 'System32', 'wscript.exe')
          : 'wscript.exe';
        const psExe = process.env.SystemRoot
          ? path.join(process.env.SystemRoot, 'System32', 'WindowsPowerShell', 'v1.0', 'powershell.exe')
          : 'powershell.exe';
        const psArgs = [
          '-OldPid',
          String(process.pid),
          '-AsarPath',
          asarPath,
          '-ExePath',
          exePath,
          '-OldHash',
          oldHash || 'unknown',
          '-Relaunch',
          shouldRelaunch ? '1' : '0',
          '-BaseDir',
          baseDir,
        ];
        const useVbs = fs.existsSync(vbsPath);
        const launchExe = useVbs ? wscriptExe : psExe;
        const launchArgs = useVbs
          ? ['//B', '//Nologo', vbsPath, scriptPath, ...psArgs]
          : ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', scriptPath, ...psArgs];
        try {
          appendHookLog(baseDir, `Updater hook triggered (Pid=${process.pid}, Relaunch=${shouldRelaunch ? 1 : 0}).`);
          const child = spawn(launchExe, launchArgs, {
            detached: true,
            stdio: 'ignore',
            windowsHide: true,
          });
          if (child && typeof child.on === 'function') {
            child.on('error', (err) => {
              appendHookLog(baseDir, `Repatch bridge spawn error: ${err && err.message ? err.message : err}`);
            });
          }
          if (child && typeof child.unref === 'function') {
            child.unref();
          }
        } catch (err) {
          appendHookLog(baseDir, `Failed to spawn repatch bridge: ${err && err.message ? err.message : err}`);
        }
      }
    }

    // Install silently without auto-launching so repatch-after-update.ps1 patches app.asar before relaunch.
    return origInstall.call(this, true, false);
  };

  return true;
}

function tryPatchExportedUpdater(exported, options) {
  if (!exported || typeof exported !== 'object') return;
  if (exported.BaseUpdater) {
    patchBaseUpdaterClass(exported.BaseUpdater, options);
  }
  if (exported.autoUpdater) {
    let proto = Object.getPrototypeOf(exported.autoUpdater);
    while (proto && proto !== Object.prototype) {
      if (Object.prototype.hasOwnProperty.call(proto, 'install') && typeof proto.install === 'function') {
        patchBaseUpdaterClass({ prototype: proto }, options);
        break;
      }
      proto = Object.getPrototypeOf(proto);
    }
  }
}

function init(options = {}) {
  if (global.__AGY_CN_UPDATER_HOOK_LOADED__) return;
  global.__AGY_CN_UPDATER_HOOK_LOADED__ = true;

  for (const cached of Object.values(require.cache)) {
    if (cached && cached.exports) {
      tryPatchExportedUpdater(cached.exports, options);
    }
  }

  if (!Module.__agyCnUpdaterLoadWrapped) {
    Module.__agyCnUpdaterLoadWrapped = true;
    const origLoad = Module._load;
    Module._load = function wrappedModuleLoad(request, parent, isMain) {
      const exported = origLoad.call(this, request, parent, isMain);
      try {
        if (
          typeof request === 'string' &&
          (request === 'electron-updater' || request.endsWith('/BaseUpdater') || request.endsWith('\\BaseUpdater'))
        ) {
          tryPatchExportedUpdater(exported, options);
        }
      } catch {
        // Never interfere with module loading.
      }
      return exported;
    };
  }
}

module.exports = init;
