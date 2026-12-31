@echo off
setlocal
chcp 65001 >nul
title 《科大战境 // USTC: BREACH》 — EAST CAMPUS TACTICAL OPERATIONS
cd /d "%~dp0"

if exist "build\USTC_Campus_Combat.exe" (
    echo Launching 《科大战境 // USTC: BREACH》 (EAST CAMPUS TACTICAL OPERATIONS)...
    start "" "build\USTC_Campus_Combat.exe"
    exit /b 0
)

if exist "tools\godot\Godot_v4.8-stable_win64.exe" (
    echo Standalone EXE not found in build\, launching 《科大战境 // USTC: BREACH》 via portable Godot 4.8...
    start "" "tools\godot\Godot_v4.8-stable_win64.exe" --path "."
    exit /b 0
)

echo [ERROR] Neither build\USTC_Campus_Combat.exe nor tools\godot\Godot_v4.8-stable_win64.exe was found.
pause
exit /b 1
