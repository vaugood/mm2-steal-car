@echo off
rem Installs Modtown Madness 2 (see README.md). Asks for the game folder
rem unless you pass one:  install.cmd "D:\Games\Midtown Madness 2"
if "%~1"=="" (
  powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1"
) else (
  powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1" -GameDir "%~1"
)
if errorlevel 1 echo Install FAILED, see the message above.
pause
