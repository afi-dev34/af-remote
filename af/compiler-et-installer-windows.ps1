# AF-Remote : compiler, installer et lancer sur le PC de dev, en un double-clic.
# Lancé par « AF-Remote - compiler et installer.cmd » (bureau), qui met d'abord ce dépôt à jour (branche dev)
# et demande les droits d'administrateur (nécessaires à l'installation).
# Journal : C:\dev\af-outils\compiler-et-installer.log
$ErrorActionPreference = "Stop"
$Host.UI.RawUI.WindowTitle = "AF-Remote : compilation et installation"
$outils = "C:\dev\af-outils"
$application = "C:\dev\af-remote-windows\AF-Remote.exe"
$installe = "C:\Program Files\AF-Remote\AF-Remote.exe"
New-Item -ItemType Directory -Force $outils | Out-Null
Start-Transcript -Path "$outils\compiler-et-installer.log" -Force | Out-Null

function Etape($texte) { Write-Host ""; Write-Host "==> $texte" -ForegroundColor Cyan }

$ok = $false
try {
  $tache = Get-ScheduledTask -TaskName "AF-Remote compilation" -ErrorAction SilentlyContinue
  if ($tache -and $tache.State -eq "Running") {
    Etape "Une compilation lancée à distance tourne déjà : attente de sa fin"
    while ((Get-ScheduledTask -TaskName "AF-Remote compilation").State -eq "Running") { Start-Sleep 15; Write-Host "." -NoNewline }
    Write-Host ""
  }

  Etape "Compilation (quelques minutes, plus longue après une mise à jour de RustDesk)"
  $debut = Get-Date
  & "C:\dev\af-remote\af\compiler-windows.ps1"
  Write-Host ("Compilée en {0:mm} min {0:ss} s" -f ((Get-Date) - $debut))

  Etape "Installation (remplace la version installée, service compris)"
  Get-Process -Name "AF-Remote" -ErrorAction SilentlyContinue | Where-Object { $_.SessionId -ne 0 } | Stop-Process -Force
  $p = Start-Process -FilePath $application -ArgumentList "--silent-install" -PassThru
  if (-not $p.WaitForExit(180000)) { throw "L'installation ne s'est pas terminée en 3 minutes." }
  $limite = (Get-Date).AddSeconds(60)
  while ((Get-Service -Name "AF-Remote" -ErrorAction SilentlyContinue).Status -ne "Running") {
    if ((Get-Date) -gt $limite) { throw "Le service AF-Remote n'a pas redémarré." }
    Start-Sleep 2
  }
  Write-Host "Service AF-Remote : démarré"

  Etape "Lancement d'AF-Remote"
  if (-not (Get-Process -Name "AF-Remote" -ErrorAction SilentlyContinue | Where-Object { $_.SessionId -ne 0 -and $_.MainWindowHandle -ne 0 })) {
    Start-Process -FilePath $installe
  }
  $ok = $true
} catch {
  Write-Host ""
  Write-Host "ÉCHEC : $($_.Exception.Message)" -ForegroundColor Red
  Write-Host "Détail dans $outils\compiler-et-installer.log"
} finally {
  Stop-Transcript | Out-Null
}

Write-Host ""
if ($ok) {
  Write-Host "AF-Remote est à jour : $(git -C C:\dev\af-remote log --oneline -1)" -ForegroundColor Green
  Write-Host "Essai : depuis le Mac, connectez-vous à ce poste pour voir la demande, puis la bulle."
}
Read-Host "Entrée pour fermer"
