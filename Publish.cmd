@echo off
powershell -NoProfile -ExecutionPolicy RemoteSigned -File "%~dp0tools\publish.ps1" %*
pause
