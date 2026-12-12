# AF-Remote : préparation d'une version Windows pour License Vault, en un double-clic
# (« AF-Remote - preparer pour License Vault.cmd » sur le Bureau, qui met d'abord le dépôt à jour sur dev).
#
#   1. compile l'application (af/compiler-windows.ps1) ;
#   2. la signe avec le certificat de signature de code (carte à puce : le code PIN est demandé à l'écran) ;
#   3. fabrique l'archive de mise à jour (.zip, pour Sparkle) et l'installeur à donner aux clients
#      (AF-Remote-<version>-install.exe : un nom en « install.exe » ouvre directement l'écran d'installation) ;
#   4. range le tout sur le Bureau dans « AF-Remote <version> (<build>) - License Vault », avec la marche à suivre,
#      et en dépose une copie sur le serveur local (W:\AF-Remote) pour la récupérer depuis le Mac.
#
# Sans administrateur : la session normale voit le lecteur W: et la carte de signature.
# Journal : C:\dev\af-outils\preparation-publication.log
param([switch]$SansSignature)
$ErrorActionPreference = "Stop"
$Host.UI.RawUI.WindowTitle = "AF-Remote : préparation pour License Vault"
$racine = "C:\dev"
$depot = "$racine\af-remote"
$application = "$racine\af-remote-windows"
$outils = "$racine\af-outils"
New-Item -ItemType Directory -Force $outils | Out-Null
Start-Transcript -Path "$outils\preparation-publication.log" -Force | Out-Null

function Etape($texte) { Write-Host ""; Write-Host "==> $texte" -ForegroundColor Cyan }
function Attention($texte) { Write-Host $texte -ForegroundColor Yellow }

# Certificat de signature de code (carte à puce d'AF Informatique), le plus récent encore valide
function Certificat {
  Get-ChildItem Cert:\CurrentUser\My -CodeSigningCert |
    Where-Object { $_.NotAfter -gt (Get-Date) -and $_.HasPrivateKey } |
    Sort-Object NotAfter -Descending | Select-Object -First 1
}

function Signer($cert, [string[]]$fichiers) {
  if (-not $cert -or $fichiers.Count -eq 0) { return }
  $signtool = Get-ChildItem "${env:ProgramFiles(x86)}\Windows Kits\10\bin\*\x64\signtool.exe" -ErrorAction SilentlyContinue |
    Sort-Object FullName | Select-Object -Last 1
  if (-not $signtool) { throw "signtool.exe introuvable (kit Windows 10/11)." }
  # Un seul appel : le code PIN de la carte n'est demandé qu'une fois
  & $signtool.FullName sign /sha1 $cert.Thumbprint /fd sha256 /tr http://timestamp.digicert.com /td sha256 /q $fichiers
  if ($LASTEXITCODE -ne 0) { throw "Signature refusée (code PIN annulé ou carte retirée ?)." }
}

$ok = $false
try {
  # Version déclarée dans af/version.env (passer à la suivante sur le Mac : ./af/version.sh suivante windows)
  $reglages = @{}
  Get-Content "$depot\af\version.env" | Where-Object { $_ -match '^(VERSION_WINDOWS|BUILD_WINDOWS)=(.+)$' } |
    ForEach-Object { $reglages[$Matches[1]] = $Matches[2].Trim() }
  $version = $reglages['VERSION_WINDOWS']; $build = $reglages['BUILD_WINDOWS']
  if ($version -notmatch '^\d+\.\d+\.\d+$' -or $build -notmatch '^\d+$') { throw "af/version.env illisible ($version / $build)." }
  $commit = (git -C $depot rev-parse --short HEAD).Trim()
  Write-Host "AF-Remote Windows $version ($build), code $commit"

  # Déjà publiée ? (appcast public de License Vault) : on peut alors seulement lui ajouter l'installeur
  # Le numéro de build de License Vault suit sa propre suite : on propose le suivant de celui publié.
  $dejaPubliee = $false
  $buildSuivant = $null
  try {
    $appcast = (Invoke-WebRequest -UseBasicParsing -TimeoutSec 15 "https://licences.af-informatique.com/api/v1/windows/apps/sparkle/af-remote/appcast.xml").Content
    $dejaPubliee = $appcast -match ('shortVersionString="' + [regex]::Escape($version) + '"')
    $builds = [regex]::Matches($appcast, 'sparkle:version="(\d+)"') | ForEach-Object { [int]$_.Groups[1].Value }
    if ($builds) { $buildSuivant = ($builds | Measure-Object -Maximum).Maximum + 1 }
  } catch { Attention "License Vault injoignable : impossible de vérifier si la $version est déjà publiée." }
  if ($dejaPubliee) {
    Attention "La version $version est déjà publiée dans License Vault."
    Attention "Pour une nouvelle version : sur le Mac, ./af/version.sh suivante windows, puis relancer ce script."
    Attention "On continue : l'installeur pourra être ajouté à la $version déjà en ligne."
  }

  $cert = $null
  if (-not $SansSignature) {
    $cert = Certificat
    if ($cert) {
      $jours = [int]($cert.NotAfter - (Get-Date)).TotalDays
      Write-Host "Signature : $($cert.GetNameInfo('SimpleName', $false)), valable jusqu'au $($cert.NotAfter.ToString('dd/MM/yyyy'))"
      if ($jours -lt 30) { Attention "Le certificat de signature expire dans $jours jours : pensez à le renouveler." }
    } else {
      Attention "Aucun certificat de signature valide (carte branchée ?) : l'application ne sera PAS signée."
      Attention "Windows (Smart App Control, SmartScreen) peut alors bloquer AF-Remote chez les clients."
      $reponse = Read-Host "Continuer sans signature ? (o/N)"
      if ($reponse -notmatch '^[oO]') { throw "Arrêt demandé : branchez la carte de signature puis relancez." }
    }
  }

  $tache = Get-ScheduledTask -TaskName "AF-Remote compilation" -ErrorAction SilentlyContinue
  if ($tache -and $tache.State -eq "Running") {
    Etape "Une compilation lancée à distance tourne déjà : attente de sa fin"
    while ((Get-ScheduledTask -TaskName "AF-Remote compilation").State -eq "Running") { Start-Sleep 15; Write-Host "." -NoNewline }
    Write-Host ""
  }

  Etape "1/4 Compilation (quelques minutes, plus longue après une mise à jour de RustDesk)"
  $debut = Get-Date
  & "$depot\af\compiler-windows.ps1" -SansMiseAJour
  Write-Host ("Compilée en {0:mm} min {0:ss} s" -f ((Get-Date) - $debut))
  $lue = (Get-Content -LiteralPath "$application\af-version.txt" -TotalCount 1).Trim()
  if ($lue -ne $version) { throw "Version compilée ($lue) différente de af/version.env ($version)." }

  Etape "2/4 Signature de l'application"
  if ($cert) {
    # Nos fichiers et ceux de Flutter / RustDesk ; ceux déjà signés (Microsoft…) restent tels quels
    $aSigner = Get-ChildItem $application -Recurse -Include *.exe, *.dll |
      Where-Object { (Get-AuthenticodeSignature $_.FullName).Status -ne 'Valid' } | ForEach-Object FullName
    Write-Host "$($aSigner.Count) fichiers à signer : saisissez le code PIN de la carte s'il est demandé."
    Signer $cert $aSigner
    $principal = Get-AuthenticodeSignature "$application\AF-Remote.exe"
    if ($principal.Status -ne 'Valid') { throw "AF-Remote.exe n'est pas correctement signé ($($principal.Status))." }
    Write-Host "Application signée." -ForegroundColor Green
  } else {
    Attention "Étape sautée : pas de signature."
  }

  $nomDossier = "AF-Remote $version ($build) - License Vault"
  $bureau = [Environment]::GetFolderPath("Desktop")
  $sortie = Join-Path $bureau $nomDossier
  if (Test-Path -LiteralPath $sortie) { Remove-Item -LiteralPath $sortie -Recurse -Force }
  New-Item -ItemType Directory -Force $sortie | Out-Null
  $zip = Join-Path $sortie "AF-Remote-$version.zip"
  $installeur = Join-Path $sortie "AF-Remote-$version-install.exe"

  Etape "3/4 Archive de mise à jour (.zip)"
  Compress-Archive -Path "$application\*" -DestinationPath $zip -CompressionLevel Optimal
  # Copie gardée aussi dans C:\dev\af-remote-publication, comme avant
  New-Item -ItemType Directory -Force "$racine\af-remote-publication" | Out-Null
  Copy-Item -LiteralPath $zip "$racine\af-remote-publication\AF-Remote-$version-$commit.zip" -Force
  Set-Content -LiteralPath "$outils\derniere-archive.txt" -Value "$racine\af-remote-publication\AF-Remote-$version-$commit.zip" -Encoding UTF8
  Write-Host "Archive : $zip"

  Etape "4/4 Installeur pour les clients (.exe)"
  $env:RUSTUP_HOME = "$racine\rustup"; $env:CARGO_HOME = "$racine\cargo"; $env:RUSTUP_TOOLCHAIN = "1.75"
  $env:Path = "$racine\cargo\bin;$env:Path"
  python -m pip install --quiet --disable-pip-version-check -r "$depot\libs\portable\requirements.txt"
  if ($LASTEXITCODE -ne 0) { throw "Installation des modules Python de l'installeur impossible." }
  Push-Location "$depot\libs\portable"
  try {
    python .\generate.py -f $application -o . -e "$application\AF-Remote.exe"
    if ($LASTEXITCODE -ne 0) { throw "Fabrication de l'installeur : échec ($LASTEXITCODE)." }
  } finally { Pop-Location }
  # libs/portable fait partie de l'espace de travail Cargo : le programme sort dans le dossier target du dépôt
  Copy-Item "$depot\target\release\rustdesk-portable-packer.exe" $installeur -Force
  if ($cert) {
    Signer $cert @($installeur)
    Write-Host "Installeur signé." -ForegroundColor Green
  }
  Write-Host "Installeur : $installeur"

  # Marche à suivre, à côté des fichiers
  $signe = if ($cert) { "oui ($($cert.GetNameInfo('SimpleName', $false)))" } else { "NON : Windows risque de bloquer AF-Remote chez les clients" }
  $marche = if ($dejaPubliee) {
@"
La version $version est DÉJÀ publiée : ne pas la republier.
License Vault > AF Remote > Historique des versions > v$version > « Ajouter l'installeur .exe… »
et choisir AF-Remote-$version-install.exe.
"@
  } else {
@"
License Vault > AF Remote > « Nouvelle Release » :
  - Version : $version      Build : $(if ($buildSuivant) { "$buildSuivant (le suivant dans License Vault)" } else { "le suivant de la dernière version dans License Vault" })
  - Exécutable pour Sparkle PC : AF-Remote-$version.zip
  - Installeur pour les clients : AF-Remote-$version-install.exe
  - Notes de version : projet « AF-Remote » des notes de version
"@
  }
  $lisezMoi = @"
AF-Remote Windows $version ($build) — préparé le $(Get-Date -Format 'dd/MM/yyyy HH:mm')
Code : branche dev, commit $commit
Signé : $signe

Fichiers :
  AF-Remote-$version.zip          mise à jour automatique (Sparkle) des postes déjà équipés
  AF-Remote-$version-install.exe  installeur à donner aux clients (menu Partage de License Vault)

$marche
"@
  Set-Content -LiteralPath (Join-Path $sortie "A LIRE - License Vault.txt") -Value $lisezMoi -Encoding UTF8

  # Copie sur le serveur local, pour la récupérer depuis le Mac (smb://192.168.1.100/Serveur-AFI/AF-Remote)
  cmd /c "dir W:\ >nul 2>&1" | Out-Null
  $depose = $null
  foreach ($d in @("W:\AF-Remote", "\\192.168.1.100\Serveur-AFI\AF-Remote")) {
    try {
      New-Item -ItemType Directory -Force $d -ErrorAction Stop | Out-Null
      $cible = Join-Path $d $nomDossier
      if (Test-Path -LiteralPath $cible) { Remove-Item -LiteralPath $cible -Recurse -Force }
      Copy-Item -LiteralPath $sortie -Destination $cible -Recurse -Force -ErrorAction Stop
      $depose = $cible
      break
    } catch { }
  }

  Write-Host ""
  Write-Host "Prêt : $sortie" -ForegroundColor Green
  if ($depose) { Write-Host "Copie sur le serveur : $depose (Mac : smb://192.168.1.100/Serveur-AFI/AF-Remote)" -ForegroundColor Green }
  else { Attention "Copie sur le serveur local impossible : prenez les fichiers sur le Bureau du PC." }
  Write-Host ""
  Write-Host $marche
  Start-Process explorer.exe -ArgumentList "`"$sortie`""
  $ok = $true
} catch {
  Write-Host ""
  Write-Host "ÉCHEC : $($_.Exception.Message)" -ForegroundColor Red
  Write-Host "Détail dans $outils\preparation-publication.log"
} finally {
  Stop-Transcript | Out-Null
}
if (-not $ok) { exit 1 }
