@echo off
netstat -ano | findstr /R /C:":8726 .*LISTENING" >nul 2>&1
if errorlevel 1 (
    start "" /B powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0dashboard\dashboard_server.ps1"
    timeout /t 2 /nobreak >nul
)
start "" "http://localhost:8726"