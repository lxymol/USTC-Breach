@echo off
chcp 65001 >nul
title 《科大战境 // USTC: BREACH》 — Dual-Window Local Multiplayer Self-Test
cd /d "%~dp0"

set "EXE_PATH=%~dp0build\USTC_Campus_Combat.exe"
set "GODOT_EXE=%~dp0tools\godot\Godot_v4.8-stable_win64.exe"

echo ============================================================================
echo   《科大战境 // USTC: BREACH》 — EAST CAMPUS TACTICAL OPERATIONS
echo   本机双开联机自测启动器 (Host + Client Side-by-Side)
echo ============================================================================
echo   左侧窗口 1 (房主): 房主_科大1号  [UDP 7778 自动广播 / ENet 7777]
echo   右侧窗口 2 (客机): 校友_科大2号  [自动静音 / 自动直连 127.0.0.1:7777]
echo ============================================================================
echo.

if exist "%EXE_PATH%" (
    echo [1/2] 正在启动左侧房主窗口...
    start "USTC_BREACH_Host" "%EXE_PATH%" --windowed --win-rect 20,80,940,540 --nick 房主_科大1号 --auto-host
    timeout /t 3 /nobreak >nul
    echo [2/2] 正在启动右侧客机窗口 (自动连接 127.0.0.1:7777)...
    start "USTC_BREACH_Client" "%EXE_PATH%" --windowed --win-rect 970,80,940,540 --mute --nick 校友_科大2号 --auto-join 127.0.0.1:7777
    goto :eof
)

if exist "%GODOT_EXE%" (
    echo [提示] 未找到 build\USTC_Campus_Combat.exe，使用内置 Godot 4.8 开发版双开...
    start "USTC_BREACH_Host" "%GODOT_EXE%" --path "%~dp0" -- --windowed --win-rect 20,80,940,540 --nick 房主_科大1号 --auto-host
    timeout /t 3 /nobreak >nul
    start "USTC_BREACH_Client" "%GODOT_EXE%" --path "%~dp0" -- --windowed --win-rect 970,80,940,540 --mute --nick 校友_科大2号 --auto-join 127.0.0.1:7777
    goto :eof
)

echo [错误] 未找到 build\USTC_Campus_Combat.exe 或 tools\godot\Godot_v4.8-stable_win64.exe！
pause
