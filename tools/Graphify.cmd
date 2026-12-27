@echo off
setlocal
cd /d "%~dp0.."
set "BIN=%LOCALAPPDATA%\GraphifyGGD\Scripts"
if not exist "%BIN%\graphify.exe" (
  echo GraphifyGGD is missing. See doc\README.md.
  pause
  exit /b 1
)
if not "%~1"=="" (
  "%BIN%\graphify.exe" %* --graph ".godot\graphify-out\graph.json"
  exit /b
)
"%BIN%\python.exe" tools\graphify_godot.py
if errorlevel 1 (
  pause
  exit /b 1
)
start "" ".godot\graphify-out\graph.html"
