@echo off
rem Maintainer only: builds and signs a release (see release.ps1).
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0release.ps1" %*
pause
