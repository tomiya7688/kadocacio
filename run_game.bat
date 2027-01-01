@echo off
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "scripts\tools\start_godot_game.ps1" %*
set "GAME_EXIT=%errorlevel%"
if "%GAME_EXIT%"=="0" exit /b 0
echo.
echo The game could not be started or stopped because of an error. The previous Python version can be started with run_game_python.bat.
if "%~1"=="" pause
exit /b %GAME_EXIT%
