@echo off
rem Double-click to patch granny2.dll of Anno 1404 (see README.md).
rem You can also drag the game folder onto this file.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Fix-Anno1404-Granny2.ps1" %1
pause
