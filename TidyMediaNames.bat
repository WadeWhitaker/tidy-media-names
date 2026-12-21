@echo off
title Tidy Media Names
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0TidyMediaNames.ps1" %*
echo.
pause
