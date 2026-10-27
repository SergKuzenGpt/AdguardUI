@echo off
setlocal
set "SCRIPT=%~dp01-prepare-panel-v2.ps1"
set "PANEL_VERSION=unknown"
if exist "%~dp0VERSION" set /p "PANEL_VERSION="<"%~dp0VERSION"

echo.
echo === AdGuard VPN Panel v%PANEL_VERSION% preparation ===
echo This step installs lighttpd/CGI, jq, timeout and configures a new router.
set "ROUTER_HOST=%~1"
if not defined ROUTER_HOST echo Router address: automatic discovery

set "ROUTER_USER="
set /p "ROUTER_USER=SSH user [admin]: "
if not defined ROUTER_USER set "ROUTER_USER=admin"

set "SSH_PORT="
set /p "SSH_PORT=SSH port [1992]: "
if not defined SSH_PORT set "SSH_PORT=1992"

echo.
echo SSH user and port: %ROUTER_USER%:%SSH_PORT%
echo.
where pwsh.exe >nul 2>&1
if not errorlevel 1 (
  pwsh.exe -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT%" -RouterHost "%ROUTER_HOST%" -RouterUser "%ROUTER_USER%" -SshPort %SSH_PORT%
) else (
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT%" -RouterHost "%ROUTER_HOST%" -RouterUser "%ROUTER_USER%" -SshPort %SSH_PORT%
)
set "PREPARE_EXIT=%ERRORLEVEL%"
echo.
pause
exit /b %PREPARE_EXIT%
