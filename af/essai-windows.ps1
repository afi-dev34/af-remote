# AF-Remote : essais rapides sur le PC de développement, sans compilation de publication ni License Vault.
#
#   .\af\essai-windows.ps1          INTERFACE : lance AF-Remote en mode développement (fenêtre principale, côté
#                                   technicien, vitrine, entraide…). Dans la console : r = recharger l'interface en
#                                   1 à 2 s après une modification Dart, R = redémarrer l'application, q = quitter.
#                                   Une modification Rust : quitter (q) et relancer le script (compilation reprise
#                                   là où elle en était, en mode développement).
#
#   .\af\essai-windows.ps1 -Poste   POSTE : compilation rapide (sans l'optimisation complète de la publication) qui
#                                   remplace l'AF-Remote installé sur ce PC, puis redémarre son service. Pour essayer
#                                   ce qui tourne côté poste : demande d'accord, bulle, écran masqué, télétravail,
#                                   entraide reçue. À lancer en administrateur.
#
#   -SansMiseAJour                  ne pas récupérer la branche dev (essai de fichiers modifiés sur ce PC).
#
# La version publiée reste celle de af/compiler-windows.ps1 (puis License Vault) : ce script ne sert qu'aux essais.
# La nuit, AF-Nexus peut remettre la version de License Vault sur ce poste : relancer -Poste au besoin.
param([switch]$Poste, [switch]$SansMiseAJour)
$ErrorActionPreference = "Stop"
$racine = "C:\dev"
$depot = "$racine\af-remote"
$env:RUSTUP_HOME = "$racine\rustup"; $env:CARGO_HOME = "$racine\cargo"; $env:PUB_CACHE = "$racine\pub-cache"
$env:VCPKG_ROOT = "$racine\vcpkg"; $env:LIBCLANG_PATH = "C:\Program Files\LLVM\bin"; $env:RUSTUP_TOOLCHAIN = "1.75"
$env:Path = "$racine\cargo\bin;$racine\flutter\bin;C:\Program Files\LLVM\bin;$env:Path"
# Mêmes options que la publication (build.py --flutter --hwcodec --vram)
$fonctions = "flutter,hwcodec,vram"

Set-Location $depot
if (-not $SansMiseAJour) {
  git fetch origin dev
  git checkout dev
  git merge --ff-only origin/dev
  git submodule update --init --recursive
}
Write-Host "Version : $(git log --oneline -1)"

# Pont Rust-Flutter : régénéré seulement si l'interface Rust exposée à Flutter a changé
$ffi = Get-Item "$depot\src\flutter_ffi.rs"
$pont = "$depot\flutter\lib\generated_bridge.dart"
if (-not (Test-Path $pont) -or (Get-Item $pont).LastWriteTime -lt $ffi.LastWriteTime) {
  Write-Host "Pont Rust-Flutter à régénérer…"
  Push-Location flutter; flutter pub get; Pop-Location
  flutter_rust_bridge_codegen --rust-input ./src/flutter_ffi.rs --dart-output ./flutter/lib/generated_bridge.dart `
    --c-output ./flutter/macos/Runner/bridge_generated.h
  Copy-Item ./flutter/macos/Runner/bridge_generated.h ./flutter/ios/Runner/bridge_generated.h -Force
}

if (-not $Poste) {
  # ---- INTERFACE : mode développement, rechargement à chaud --------------------------------------------------
  # Bibliothèque Rust en mode développement (target\debug, lue par la version de développement de Flutter)
  cargo build --features $fonctions --lib
  if ($LASTEXITCODE -ne 0) { throw "Compilation Rust (développement) : échec ($LASTEXITCODE)" }
  # Une seule fenêtre principale AF-Remote à la fois : celle de l'AF-Remote installé (lancée sans argument) est fermée,
  # sinon la version de développement lui passerait la main. Service, connexions et icône restent en place.
  Get-CimInstance Win32_Process -Filter "Name = 'AF-Remote.exe'" |
    Where-Object { $_.CommandLine -notmatch '--' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
  Write-Host ""
  Write-Host "AF-Remote en mode développement. Console : r = recharger l'interface, R = redémarrer, q = quitter." -ForegroundColor Green
  Write-Host "Le service AF-Remote installé sur ce PC reste celui qui reçoit les connexions (côté poste : -Poste)." -ForegroundColor DarkGray
  Push-Location flutter
  try { flutter run -d windows } finally { Pop-Location }
  return
}

# ---- POSTE : compilation rapide qui remplace l'AF-Remote installé ----------------------------------------------
$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
  [Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $admin) { throw "Mode -Poste : lancer PowerShell en administrateur (le service AF-Remote est remplacé)." }

# Optimisation complète (LTO, une seule unité) désactivée et dossier de compilation à part : les essais ne touchent
# jamais aux fichiers de la publication (target\release), et chaque essai ne recompile que ce qui a changé.
$cible = "$racine\af-remote-essai-target"
$env:CARGO_TARGET_DIR = $cible
$env:CARGO_PROFILE_RELEASE_LTO = "false"
$env:CARGO_PROFILE_RELEASE_CODEGEN_UNITS = "16"
$env:CARGO_PROFILE_RELEASE_INCREMENTAL = "true"
cargo build --features $fonctions --lib --release
if ($LASTEXITCODE -ne 0) { throw "Compilation Rust (essai) : échec ($LASTEXITCODE)" }
Remove-Item Env:CARGO_TARGET_DIR, Env:CARGO_PROFILE_RELEASE_LTO, Env:CARGO_PROFILE_RELEASE_CODEGEN_UNITS, Env:CARGO_PROFILE_RELEASE_INCREMENTAL

Push-Location flutter
try {
  flutter build windows --release
  if ($LASTEXITCODE -ne 0) { throw "Compilation Flutter : échec ($LASTEXITCODE)" }
} finally { Pop-Location }
$sortie = "$depot\flutter\build\windows\x64\runner\Release"
# La bibliothèque Rust de l'essai remplace celle de la publication dans le dossier produit
Copy-Item "$cible\release\librustdesk.dll" "$sortie\librustdesk.dll" -Force
if (Test-Path "$cible\release\deps\dylib_virtual_display.dll") {
  Copy-Item "$cible\release\deps\dylib_virtual_display.dll" $sortie -Force
}

$installe = "C:\Program Files\AF-Remote"
if (-not (Test-Path "$installe\AF-Remote.exe")) { throw "AF-Remote n'est pas installé dans $installe." }
Write-Host "Remplacement de l'AF-Remote installé (service arrêté puis relancé)…"
Stop-Service -Name "AF-Remote" -Force -ErrorAction SilentlyContinue
Get-Process -Name "AF-Remote" -ErrorAction SilentlyContinue | Stop-Process -Force
Start-Sleep -Seconds 2
# Copie de l'application ; les fichiers propres à l'installation restent (af-version.txt lu par l'agent, composant et
# pilote de l'écran masqué)
robocopy $sortie $installe /E /NFL /NDL /NJH /NJS /XF "rustdesk.exe" "af-version.txt" "WindowInjection.dll" | Out-Null
Copy-Item "$sortie\rustdesk.exe" "$installe\AF-Remote.exe" -Force
Start-Service -Name "AF-Remote"
Write-Host "AF-Remote d'essai installé ($(git -C $depot log --oneline -1)). Service relancé." -ForegroundColor Green
