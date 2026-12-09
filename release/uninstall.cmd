@echo off
rem Uninstalls Modtown Madness 2 (see README.md). Asks for the game folder
rem unless you pass one:  uninstall.cmd "D:\Games\Midtown Madness 2"
if "%~1"=="" (
  powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0uninstall.ps1"
) else (
  powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0uninstall.ps1" -GameDir "%~1"
)
if errorlevel 1 echo Uninstall FAILED, see the message above.
pause
