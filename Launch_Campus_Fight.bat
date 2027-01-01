@echo off
cd /d "%~dp0"
if exist "build\CampusFight\CampusFight.exe" (
    start "" "build\CampusFight\CampusFight.exe" %*
) else (
    echo [ERROR] build\CampusFight\CampusFight.exe not found!
    pause
)
