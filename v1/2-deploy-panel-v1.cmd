@echo off
setlocal
set "SCRIPT=%~dp02-deploy-panel-v1.ps1"

echo.
echo === AdGuard VPN Panel v1 deployment ===
set "ROUTER_HOST="
set /p "ROUTER_HOST=Router IP address or hostname: "
if not defined ROUTER_HOST (
  echo Router IP address or hostname is required.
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
set "DEPLOY_EXIT=%ERRORLEVEL%"
echo.
pause
exit /b %DEPLOY_EXIT%
