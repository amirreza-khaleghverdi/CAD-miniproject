@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0run_sim.ps1"
exit /b %ERRORLEVEL%
