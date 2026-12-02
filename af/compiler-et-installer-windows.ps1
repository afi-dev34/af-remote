# AF-Remote : compiler, installer et lancer sur le PC de dev, en un double-clic, puis préparer l'archive à publier
# dans License Vault (AF-Remote-<version>-<commit>.zip), déposée sur le serveur local (W:\AF-Remote).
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
  Etape "Préparation de la version à publier (License Vault)"
  $version = (Select-String -Path "C:\dev\af-remote\Cargo.toml" -Pattern '^version\s*=\s*"([^"]+)"' | Select-Object -First 1).Matches[0].Groups[1].Value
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
  # Dépôt sur le serveur local (lecteur W: = \\192.168.1.100\Serveur-AFI), repris depuis le Mac pour License Vault
  $depot = $null
  foreach ($d in @("\\192.168.1.100\Serveur-AFI\AF-Remote", "W:\AF-Remote")) {
    try {
      New-Item -ItemType Directory -Force $d -ErrorAction Stop | Out-Null
      Copy-Item -LiteralPath $zip -Destination $d -Force -ErrorAction Stop
      $depot = $d; break
    } catch { }
  }
  if ($depot) {
    Write-Host "Déposée sur le serveur : $depot (Mac : smb://192.168.1.100/Serveur-AFI/AF-Remote)" -ForegroundColor Green
  } else {
    Write-Host "Serveur local injoignable : l'archive reste dans $publication" -ForegroundColor Yellow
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
