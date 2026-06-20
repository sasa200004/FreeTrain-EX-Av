@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0Install-FreeTrain.ps1"
exit /b %errorlevel%

