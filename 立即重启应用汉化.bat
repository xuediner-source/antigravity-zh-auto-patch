@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\restart-and-apply.ps1" %*
if errorlevel 1 pause
