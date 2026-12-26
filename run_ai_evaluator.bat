@echo off
setlocal EnableExtensions
cd /d "%~dp0"
rem chcp must run before any Japanese text so cmd.exe reads the rest of this file as UTF-8.
chcp 65001 > nul
set "PYTHONUTF8=1"
set "PYTHONIOENCODING=utf-8"
set "PYTHON_CMD=py"
if exist ".venv\Scripts\python.exe" set "PYTHON_CMD=.venv\Scripts\python.exe"
"%PYTHON_CMD%" -m scripts.tools.ai_evaluator %*
set "KADOKA_EXIT_CODE=%ERRORLEVEL%"
if not "%KADOKA_EXIT_CODE%"=="0" (
  echo.
  echo AI評価を実行できませんでした。終了コード %KADOKA_EXIT_CODE%
)
if not "%KADOKA_NO_PAUSE%"=="1" pause
exit /b %KADOKA_EXIT_CODE%
