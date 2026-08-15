@echo off
setlocal
set "WORKSPACE_ROOT=%~dp0"
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%WORKSPACE_ROOT%workspace.ps1" %*
endlocal
