@echo off
title GHOST SPECTRE // SETUP
if not exist "%~dp0System\Menu.ps1" goto notextracted
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0System\Menu.ps1"
goto :eof

:notextracted
color 0E
echo.
echo   GHOST SETUP can't start from inside the zip file.
echo.
echo   1. Close this window.
echo   2. Right-click the GHOST SETUP zip file and choose "Extract All...", then click "Extract".
echo   3. Open the new folder and double-click  GHOST SETUP.bat  again.
echo.
pause
