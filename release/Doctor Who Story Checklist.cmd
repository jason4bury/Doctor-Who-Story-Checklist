@echo off
rem Doctor Who Story Checklist - double-click to start it.
rem Each time, this makes (or refreshes) the Doctor Who Story Checklist shortcut in this folder and in the Start menu,
rem then starts Doctor Who Story Checklist from it. After the first run you can use the shortcut, the Start menu or
rem a pinned taskbar button instead: they start Doctor Who Story Checklist without a console window.
rem The execution-policy bypass applies to Doctor Who Story Checklist's own run only; no Windows settings are changed.
rem If Doctor Who Story Checklist doesn't open, run   "Doctor Who Story Checklist.cmd" debug   to start it in this window and see any errors.
setlocal
set "PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if /i "%~1"=="debug" (
    "%PS%" -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0Doctor-Who-Story-Checklist.ps1"
    pause
    exit /b
)
"%PS%" -NoProfile -ExecutionPolicy Bypass -File "%~dp0New-DoctorWhoStoryChecklistShortcut.ps1" -Launch
if errorlevel 1 pause
