@echo off
rem Launch Midtown Madness 2 from this project folder for development.
rem   -nomovie   skip the intro video (it uses the Indeo 5 codec, which Windows 10 can't play)
rem   -windowed  run in a window
rem Any extra arguments are passed through, e.g.  launch.cmd -nopause
cd /d "%~dp0"
start "" "%~dp0midtown2.exe" -nomovie -windowed %*
