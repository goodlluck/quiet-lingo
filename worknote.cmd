@echo off
setlocal
set "WORKNOTE_ROOT=%~dp0"
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%WORKNOTE_ROOT%worknote.ps1" %*
endlocal
