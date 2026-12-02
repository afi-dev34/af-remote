# AF-Remote : compiler, installer et lancer sur le PC de dev, en un double-clic, puis préparer l'archive à publier
# dans License Vault (AF-Remote-<version>-<commit>.zip), déposée ensuite sur le serveur local (W:\AF-Remote) par
# af/deposer-archive-windows.ps1, lancé dans la session normale.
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

  # AF-Remote est relancé ensuite par le raccourci, dans la session normale (pas en administrateur) : un programme
  # lancé d'ici ferait attendre le raccourci jusqu'à sa fermeture, et le dépôt sur W: ne partirait jamais.
  Etape "Préparation de la version à publier (License Vault)"
  # Numéro écrit par compiler-windows.ps1 (« 1.5.3.27951 ») : c'est lui que License Vault et AF-Nexus comparent
  $version = (Get-Content -LiteralPath "C:\dev\af-remote-windows\af-version.txt" -TotalCount 1).Trim()
  $commit = (git -C C:\dev\af-remote rev-parse --short HEAD).Trim()
  $publication = "C:\dev\af-remote-publication"
  New-Item -ItemType Directory -Force $publication | Out-Null
  $zip = Join-Path $publication "AF-Remote-$version-$commit.zip"
  if (Test-Path $zip) { Remove-Item $zip -Force }
  Compress-Archive -Path "C:\dev\af-remote-windows\*" -DestinationPath $zip -CompressionLevel Optimal
  $empreinte = (Get-FileHash -Algorithm SHA512 -LiteralPath $zip).Hash.ToLowerInvariant()
  $taille = [math]::Round((Get-Item $zip).Length / 1MB, 1)
  Write-Host "Archive : $zip ($taille Mo)"
  Write-Host "Version à indiquer dans License Vault : $version"
  # Le dépôt sur le serveur local (lecteur W:) se fait ensuite depuis la session normale : en administrateur,
  # Windows ne voit ni le lecteur W: ni l'identifiant du partage (af/deposer-archive-windows.ps1).
  Set-Content -LiteralPath "$outils\derniere-archive.txt" -Value $zip -Encoding UTF8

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
# Fenêtre gardée seulement en cas d'échec ; sinon le dépôt sur le serveur suit dans la fenêtre normale
if (-not $ok) { Read-Host "Entrée pour fermer" }
