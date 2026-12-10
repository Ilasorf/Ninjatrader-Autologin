@echo off
rem Runs the readable Login.ps1 next to this file.
powershell -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0Login.ps1" %*
