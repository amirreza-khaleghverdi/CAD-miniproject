@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0run_sim_ghdl.ps1"
exit /b %ERRORLEVEL%
