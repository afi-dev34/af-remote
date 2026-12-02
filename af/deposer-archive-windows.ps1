# AF-Remote : dépôt de la dernière archive (préparée par compiler-et-installer-windows.ps1) sur le serveur local,
# dans W:\AF-Remote, pour l'ajouter ensuite dans License Vault depuis le Mac (smb://192.168.1.100/Serveur-AFI/AF-Remote).
# Lancé dans la session NORMALE (pas en administrateur) : c'est elle qui voit le lecteur W: et son identifiant.
# Seul (raccourci « déposer la dernière archive ») : dépose l'archive la plus récente. Journal : C:\dev\af-outils\depot.log
$ErrorActionPreference = "Stop"
Start-Transcript -Path "C:\dev\af-outils\depot.log" -Force | Out-Null
$repere = "C:\dev\af-outils\derniere-archive.txt"
$debut = if ($args.Count -gt 0 -and $args[0]) { [datetime]::Parse($args[0]) } else { [datetime]::MinValue }
$code = 1
try {
  Write-Host ""
  if (-not (Test-Path -LiteralPath $repere) -or (Get-Item -LiteralPath $repere).LastWriteTime -lt $debut) {
    throw "Pas de nouvelle archive : la compilation a échoué ou a été interrompue (voir la fenêtre administrateur)."
  }
  $zip = (Get-Content -LiteralPath $repere -Raw).Trim()
  if (-not (Test-Path -LiteralPath $zip)) { throw "Archive introuvable : $zip" }
  $version = [regex]::Match((Split-Path $zip -Leaf), '^AF-Remote-(.+?)-[0-9a-f]+\.zip$').Groups[1].Value
  Write-Host "Archive : $zip"
  # Un lecteur réseau « déconnecté » (croix rouge) ne se reconnecte qu'à la première ouverture : cmd le fait, PowerShell non
  cmd /c "dir W:\ >nul 2>&1" | Out-Null
  $raisons = @()
  foreach ($d in @("W:\AF-Remote", "\\192.168.1.100\Serveur-AFI\AF-Remote")) {
    try {
      New-Item -ItemType Directory -Force $d -ErrorAction Stop | Out-Null
      Copy-Item -LiteralPath $zip -Destination $d -Force -ErrorAction Stop
      Write-Host "Archive déposée : $d\$(Split-Path $zip -Leaf)" -ForegroundColor Green
      if ($version) { Write-Host "Version à indiquer dans License Vault : $version" -ForegroundColor Green }
      Write-Host "Mac : smb://192.168.1.100/Serveur-AFI/AF-Remote, puis License Vault > AF Remote > Nouvelle Release."
      $code = 0
      break
    } catch { $raisons += "$d : $($_.Exception.Message)" }
  }
  if ($code -ne 0) {
    Write-Host "Dépôt impossible sur le serveur local. L'archive reste dans $zip" -ForegroundColor Yellow
    $raisons | ForEach-Object { Write-Host "  $_" -ForegroundColor Yellow }
  }
} catch {
  Write-Host $_.Exception.Message -ForegroundColor Red
} finally {
  Stop-Transcript | Out-Null
}
exit $code
