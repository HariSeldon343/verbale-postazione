@echo off
rem Apre la finestra del Verbale della postazione.
for %%F in (verbale-finestra.ps1 verbale-postazione.ps1 esame-dominio.ps1) do if not exist "%~dp0%%F" goto manca
start "" powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0verbale-finestra.ps1"
exit /b

:manca
rem Da dentro lo zip Windows estrae solo il file aperto: gli script restano fuori.
echo.
echo Lo strumento non parte.
echo Nella cartella di questo file manca almeno uno dei file necessari.
echo Di solito succede quando si apre il file senza estrarre lo zip.
echo 1. Si fa clic con il tasto destro sul file zip scaricato.
echo 2. Si sceglie "Estrai tutto...".
echo 3. Si apre la cartella estratta e si fa doppio clic sul file di avvio.
echo    Per scegliere i controlli si usa "Verbale della postazione.cmd".
echo.
pause
exit /b 1
