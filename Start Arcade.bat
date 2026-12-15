@echo off
setlocal
cd /d "%~dp0"
set "PORT="
set /p "PORT=Port to use (press Enter for 8765): "
if not defined PORT set "PORT=8765"

powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0server.ps1" -Port "%PORT%" -OpenBrowser
if errorlevel 1 (
    echo.
    echo The arcade stopped with an error. Check that the port is available and between 1 and 65535.
    pause
)
