@echo off
rem Windows chiede conferma (UAC): serve per leggere lo stato di BitLocker.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0verbale-postazione.ps1" -ComeAmministratore
