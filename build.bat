@echo off
rem Builds dist\HP2Coop.exe. Double-click it, or run: build.bat [version]
set VER=%1
if "%VER%"=="" set VER=dev
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0build.ps1" -Version %VER% -Interactive
