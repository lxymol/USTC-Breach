@echo off
chcp 65001 >nul 2>&1
title USTC 校园战境 - 一键放行多人联机防火墙 (Windows Firewall)

:: Auto-elevate to Administrator via UAC so netsh advfirewall rules always apply cleanly
net session >nul 2>&1
if %errorlevel% neq 0 (
    echo [提示] 正在请求管理员权限以放行 Windows 防火墙 (专用/公用/域网络)...
    powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)

set "ROOT_DIR=%~dp0"
set "EXE_PATH=%ROOT_DIR%build\USTC_Campus_Combat.exe"

echo ========================================================================
echo   USTC 校园战境 (USTC Campus Combat) — 一键放行多人联机防火墙
echo ========================================================================
echo.

:: Remove stale rules first to avoid duplicate entries on repeated runs
netsh advfirewall firewall delete rule name="USTC Campus Combat UDP 7777-7779 In" >nul 2>&1
netsh advfirewall firewall delete rule name="USTC Campus Combat UDP 7777-7779 Out" >nul 2>&1
netsh advfirewall firewall delete rule name="USTC Campus Combat App In" >nul 2>&1
netsh advfirewall firewall delete rule name="USTC Campus Combat App Out" >nul 2>&1

echo [1/4] 放行 UDP 7777, 7778, 7779 入站 (专用 + 公用 + 域网络)...
netsh advfirewall firewall add rule name="USTC Campus Combat UDP 7777-7779 In" dir=in action=allow protocol=UDP localport=7777,7778,7779 profile=any enable=yes >nul
if %errorlevel% neq 0 goto :FAIL

echo [2/4] 放行 UDP 7777, 7778, 7779 出站 (专用 + 公用 + 域网络)...
netsh advfirewall firewall add rule name="USTC Campus Combat UDP 7777-7779 Out" dir=out action=allow protocol=UDP localport=7777,7778,7779 profile=any enable=yes >nul
if %errorlevel% neq 0 goto :FAIL

if exist "%EXE_PATH%" (
    echo [3/4] 放行游戏主程序入站: "%EXE_PATH%" ...
    netsh advfirewall firewall add rule name="USTC Campus Combat App In" dir=in action=allow program="%EXE_PATH%" profile=any enable=yes >nul
    echo [4/4] 放行游戏主程序出站: "%EXE_PATH%" ...
    netsh advfirewall firewall add rule name="USTC Campus Combat App Out" dir=out action=allow program="%EXE_PATH%" profile=any enable=yes >nul
) else (
    echo [3/4] 提示: 未在 "%EXE_PATH%" 找到单独 exe，已通过端口规则放行全部 UDP 7777-7779 流量！
    echo [4/4] 端口规则已生效。
)

echo.
echo ========================================================================
echo   [成功] 防火墙规则已配置完成！(覆盖 Private 专用 + Public 公用 + Domain 域)
echo   - 已放行端口: UDP 7777 (游戏对战) / 7778 (多网卡与组播搜房) / 7779 (主动探测)
echo   - 校园网 (eduroam / ustcnet) 联机建议:
echo     请房主在大厅点击「复制房间码 (含 IPv4+IPv6)」发给同学粘贴直连！
echo ========================================================================
echo.
pause
exit /b 0

:FAIL
echo.
echo [错误] 添加防火墙规则失败，请确认已以「管理员身份运行」本脚本！
pause
exit /b 1
