@echo off
chcp 65001 >nul 2>&1
title Campus Fight - 一键解除安全拦截并放行联机防火墙

:: Auto-elevate to Administrator via UAC so netsh advfirewall rules always apply cleanly
net session >nul 2>&1
if %errorlevel% neq 0 (
    echo [提示] 正在请求管理员权限以解除 Windows 下载标记并放行防火墙...
    powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)

set "ROOT_DIR=%~dp0"
set "EXE_PATH=%ROOT_DIR%CampusFight.exe"
if not exist "%EXE_PATH%" set "EXE_PATH=%ROOT_DIR%build\CampusFight\CampusFight.exe"

echo ========================================================================
echo   Campus Fight — 一键解除文件拦截 + 放行多人联机防火墙
echo ========================================================================
echo.

echo [1/5] 解除目录内所有 exe / dll / bat 的 Windows 下载拦截标记 (Unblock-File)...
powershell -NoProfile -Command "Get-ChildItem -LiteralPath '%ROOT_DIR%' -Recurse -Include *.exe,*.dll,*.bat -ErrorAction SilentlyContinue | Unblock-File -ErrorAction SilentlyContinue"

:: Remove stale rules first to avoid duplicate entries on repeated runs
netsh advfirewall firewall delete rule name="Campus Fight UDP 7777-7779 In" >nul 2>&1
netsh advfirewall firewall delete rule name="Campus Fight UDP 7777-7779 Out" >nul 2>&1
netsh advfirewall firewall delete rule name="Campus Fight App In" >nul 2>&1
netsh advfirewall firewall delete rule name="Campus Fight App Out" >nul 2>&1

echo [2/5] 放行 UDP 7777, 7778, 7779 入站 (专用 + 公用 + 域网络)...
netsh advfirewall firewall add rule name="Campus Fight UDP 7777-7779 In" dir=in action=allow protocol=UDP localport=7777,7778,7779 profile=any enable=yes >nul
if %errorlevel% neq 0 goto :FAIL

echo [3/5] 放行 UDP 7777, 7778, 7779 出站 (专用 + 公用 + 域网络)...
netsh advfirewall firewall add rule name="Campus Fight UDP 7777-7779 Out" dir=out action=allow protocol=UDP localport=7777,7778,7779 profile=any enable=yes >nul
if %errorlevel% neq 0 goto :FAIL

if exist "%EXE_PATH%" (
    echo [4/5] 放行游戏主程序入站: "%EXE_PATH%" ...
    netsh advfirewall firewall add rule name="Campus Fight App In" dir=in action=allow program="%EXE_PATH%" profile=any enable=yes >nul
    echo [5/5] 放行游戏主程序出站: "%EXE_PATH%" ...
    netsh advfirewall firewall add rule name="Campus Fight App Out" dir=out action=allow program="%EXE_PATH%" profile=any enable=yes >nul
) else (
    echo [4/5] 提示: 未找到 CampusFight.exe，已通过端口规则放行全部 UDP 7777-7779 流量！
    echo [5/5] 端口规则已生效。
)

echo.
echo ========================================================================
echo   [成功] 已解除 Windows 文件拦截并完成防火墙放行！
echo   - 跨校/跨城市联机：请选择「全球联机」，创建房间后等房间号就绪再复制发给好友
echo   - 同网/热点联机：可直接选择「局域网联机」
echo ========================================================================
echo.
pause
exit /b 0

:FAIL
echo.
echo [错误] 添加防火墙规则失败，请确认已以「管理员身份运行」本脚本！
pause
exit /b 1
