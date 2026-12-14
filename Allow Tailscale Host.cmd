@echo off
setlocal
set "SCRIPT=%~dp0Allow Tailscale Host.ps1"
if not exist "%SCRIPT%" (
    echo Could not find "%SCRIPT%".
    pause
    exit /b 1
)

:: Check for administrator privileges; self-elevate with UAC if needed.
net session >nul 2>&1
if %errorlevel% neq 0 (
    echo Requesting administrator permission to add the Blood Champions Tailscale firewall rule...
    powershell -NoProfile -Command "Start-Process -FilePath 'cmd.exe' -ArgumentList '/c \"\"%~f0\" %*\"' -Verb RunAs"
    exit /b %errorlevel%
)

powershell -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT%" %*
echo.
pause
