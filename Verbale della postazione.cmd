@echo off
rem Apre la finestra del Verbale della postazione.
start "" powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0verbale-finestra.ps1"
