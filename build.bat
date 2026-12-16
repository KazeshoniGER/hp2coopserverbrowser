@echo off
rem Builds dist\HP2Coop.exe. Double-click it, or run: build.bat [version]
if "%~1"=="" (
  powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0build.ps1" -Interactive
) else (
  powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0build.ps1" -Version %1 -Interactive
)
