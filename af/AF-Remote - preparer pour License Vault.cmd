@echo off
rem AF-Remote : met a jour le code (branche dev), compile, signe (carte de signature) et prepare sur le Bureau
rem le dossier a donner a License Vault (archive .zip + installeur .exe). Double-clic, sans administrateur.
rem Copie de af\AF-Remote - preparer pour License Vault.cmd (depot af-remote).
title AF-Remote : preparation pour License Vault
set GIT_CONFIG_COUNT=1
set GIT_CONFIG_KEY_0=safe.directory
set GIT_CONFIG_VALUE_0=C:/dev/af-remote
cd /d C:\dev\af-remote
echo Mise a jour du code (branche dev)...
git fetch origin dev && git checkout dev && git merge --ff-only origin/dev
if errorlevel 1 (
  echo Mise a jour impossible : modifications locales dans C:\dev\af-remote ?
  pause
  exit /b 1
)
"C:\Program Files\PowerShell\7\pwsh.exe" -NoProfile -ExecutionPolicy Bypass -File C:\dev\af-remote\af\preparer-publication-windows.ps1
pause
