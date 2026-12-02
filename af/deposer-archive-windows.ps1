# AF-Remote : dépôt de la dernière archive (préparée par compiler-et-installer-windows.ps1) sur le serveur local,
# dans W:\AF-Remote, pour l'ajouter ensuite dans License Vault depuis le Mac (smb://192.168.1.100/Serveur-AFI/AF-Remote).
# Lancé dans la session NORMALE (pas en administrateur) : c'est elle qui voit le lecteur W: et son identifiant.
$ErrorActionPreference = "Stop"
$repere = "C:\dev\af-outils\derniere-archive.txt"
$debut = if ($args.Count -gt 0) { [datetime]::Parse($args[0]) } else { [datetime]::MinValue }
Write-Host ""
if (-not (Test-Path -LiteralPath $repere) -or (Get-Item -LiteralPath $repere).LastWriteTime -lt $debut) {
  Write-Host "Pas de nouvelle archive : la compilation a échoué ou a été interrompue (voir la fenêtre administrateur)." -ForegroundColor Red
  exit 1
}
$zip = (Get-Content -LiteralPath $repere -Raw).Trim()
if (-not (Test-Path -LiteralPath $zip)) { Write-Host "Archive introuvable : $zip" -ForegroundColor Red; exit 1 }
foreach ($d in @("W:\AF-Remote", "\\192.168.1.100\Serveur-AFI\AF-Remote")) {
  try {
    New-Item -ItemType Directory -Force $d -ErrorAction Stop | Out-Null
    Copy-Item -LiteralPath $zip -Destination $d -Force -ErrorAction Stop
    Write-Host "AF-Remote compilé, installé, et archive déposée : $d\$(Split-Path $zip -Leaf)" -ForegroundColor Green
    Write-Host "Mac : smb://192.168.1.100/Serveur-AFI/AF-Remote, puis License Vault > AF Remote > Nouvelle Release."
    exit 0
  } catch { $raison = $_.Exception.Message }
}
Write-Host "Serveur local injoignable ($raison). L'archive reste dans $zip" -ForegroundColor Yellow
exit 1
