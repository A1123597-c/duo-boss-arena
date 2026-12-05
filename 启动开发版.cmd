@echo off
setlocal
if not defined GODOT_PATH set "GODOT_PATH=E:\Godot\Godot_v4.7.2-stable_win64.exe"
if not exist "%GODOT_PATH%" (
  echo Set GODOT_PATH to the full path of the Godot editor executable.
  pause
  exit /b 1
)
if not exist "%~dp0client\native\room.bin" (
  powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\build_server.ps1"
  if errorlevel 1 (
    pause
    exit /b 1
  )
)
start "" "%GODOT_PATH%" --path "%~dp0client"
