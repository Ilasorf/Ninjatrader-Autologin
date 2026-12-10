@echo off
rem Saves your NinjaTrader credentials, moves the scripts to Documents\NT-Autologin
rem and creates the "NinjaTrader Auto Login" shortcuts. Add -Remove to delete credentials and shortcuts.
rem "& exit /b" is on the same line on purpose: Setup moves this file, and cmd must not read it again afterwards.
powershell -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0Setup.ps1" %* & exit /b
