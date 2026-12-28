@echo off
rem Sets up GeddesWorks Maxed: saves one readable script, makes a desktop shortcut to it, and runs it.
rem No administrator rights, and no Windows security setting is changed.
set "DIR=%LOCALAPPDATA%\GeddesWorksMaxed"
if not exist "%DIR%" mkdir "%DIR%"
curl.exe -fsSL --connect-timeout 10 --speed-limit 1000 --speed-time 10 --retry 3 -o "%DIR%\Maxed.new" "https://raw.githubusercontent.com/GeddesWorks/maxed-friends-pack/main/Maxed.ps1" || goto failed
move /y "%DIR%\Maxed.new" "%DIR%\Maxed.ps1" >nul || goto failed
powershell -NoProfile -Command "$s=(New-Object -ComObject WScript.Shell).CreateShortcut((Join-Path ([Environment]::GetFolderPath('Desktop')) 'Maxed.lnk')); $s.TargetPath=\"$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe\"; $s.Arguments='-NoProfile -ExecutionPolicy RemoteSigned -File \"'+$env:DIR+'\Maxed.ps1\"'; $s.IconLocation=\"$env:LOCALAPPDATA\Programs\Horizon Launcher\horizon-launcher.exe,0\"; $s.Save()" || goto failed
powershell -NoProfile -ExecutionPolicy RemoteSigned -File "%DIR%\Maxed.ps1"
exit /b
:failed
echo Setup did not finish. Check your internet connection and try again.
pause
exit /b 1