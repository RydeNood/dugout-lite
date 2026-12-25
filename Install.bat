@echo off
title Dugout - 1-Click Installer
echo.
echo =========================================================
echo   Dugout v1.0.13 - 1-Click Installer
echo   Requires: PC EA SPORTS FC 26 + FC 26 Live Editor (v26.3.x+)
echo   Live Editor is NOT bundled -- install it separately first.
echo   Not endorsed by or affiliated with EA or its licensors.
echo =========================================================
echo.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\install_helper.ps1"
echo.
pause