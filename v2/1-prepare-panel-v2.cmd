@echo off
setlocal
set "SCRIPT=%~dp01-prepare-panel-v2.ps1"

echo.
echo === AdGuard VPN Panel v2 preparation ===
echo This step installs lighttpd/CGI, jq, timeout and configures a new router.
set "ROUTER_HOST="
set /p "ROUTER_HOST=Router IPv4 address: "
if not defined ROUTER_HOST (
  echo Router IPv4 address is required.
  pause
  exit /b 1
)

set "ROUTER_USER="
set /p "ROUTER_USER=SSH user [admin]: "
if not defined ROUTER_USER set "ROUTER_USER=admin"

set "SSH_PORT="
set /p "SSH_PORT=SSH port [1992]: "
if not defined SSH_PORT set "SSH_PORT=1992"

echo.
echo Connecting to: %ROUTER_USER%@%ROUTER_HOST%:%SSH_PORT%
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
