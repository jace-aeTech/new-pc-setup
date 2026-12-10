@echo off
rem Double-click to start the aeTech New PC Setup from this drive.
rem Opens PowerShell as admin (UAC prompt) and closes this window.
set "NPS_SCRIPT=%~dp0new-pc-setup.ps1"
powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process powershell -Verb RunAs -ArgumentList ('-NoProfile -NoExit -ExecutionPolicy Bypass -File ' + [char]34 + $env:NPS_SCRIPT + [char]34)"
