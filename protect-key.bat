@echo off
rem Maintainer only: protects release.key with a password (once).
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0release.ps1" -ProtectKey
pause
