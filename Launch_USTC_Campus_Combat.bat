@echo off
setlocal
cd /d "%~dp0"

if exist "build\USTC_Campus_Combat.exe" (
    echo Launching USTC Campus Combat Standalone Desktop Software...
    start "" "build\USTC_Campus_Combat.exe" --rendering-driver vulkan --rendering-method forward_plus
    exit /b 0
)

if exist "tools\godot\Godot_v4.8-stable_win64.exe" (
    echo Standalone EXE not found in build\, launching via portable Godot 4.8 engine...
    start "" "tools\godot\Godot_v4.8-stable_win64.exe" --path "." --rendering-driver vulkan --rendering-method forward_plus
    exit /b 0
)

echo [ERROR] Neither build\USTC_Campus_Combat.exe nor tools\godot\Godot_v4.8-stable_win64.exe was found.
pause
exit /b 1
