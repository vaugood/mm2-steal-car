@echo off
rem Launch the game, wait for it to close, and save that run's logs to logs\<timestamp>\.
rem Extra options are passed to the game, e.g.  tools\run.cmd -noaudio
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0run.ps1" %*
