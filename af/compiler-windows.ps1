# AF-Remote : compilation de l'application Windows x64 sur le PC de compilation (préparé par af/preparer-windows.ps1).
# Reprend la recette de la CI RustDesk 1.5.3 pour Windows x64 : pont Rust-Flutter régénéré, puis
# build.py --portable --flutter --skip-portable-pack --hwcodec --vram.
# Résultat : C:\dev\af-remote-windows (dossier de l'application ; installation : AF-Remote.exe --silent-install, en admin).
param([switch]$SansMiseAJour)
$ErrorActionPreference = "Stop"
$racine = "C:\dev"
$depot = "$racine\af-remote"
$env:RUSTUP_HOME = "$racine\rustup"; $env:CARGO_HOME = "$racine\cargo"; $env:PUB_CACHE = "$racine\pub-cache"
$env:VCPKG_ROOT = "$racine\vcpkg"; $env:LIBCLANG_PATH = "C:\Program Files\LLVM\bin"; $env:RUSTUP_TOOLCHAIN = "1.75"
$env:Path = "$racine\cargo\bin;$racine\flutter\bin;C:\Program Files\LLVM\bin;$env:Path"

Set-Location $depot
if (-not $SansMiseAJour) {
  git fetch origin dev
  git checkout dev
  git merge --ff-only origin/dev
  git submodule update --init --recursive
}
Write-Host "Version : $(git log --oneline -1)"

# Pont Rust-Flutter (généré, non suivi par Git)
Push-Location flutter; flutter pub get; Pop-Location
flutter_rust_bridge_codegen --rust-input ./src/flutter_ffi.rs --dart-output ./flutter/lib/generated_bridge.dart `
  --c-output ./flutter/macos/Runner/bridge_generated.h
Copy-Item ./flutter/macos/Runner/bridge_generated.h ./flutter/ios/Runner/bridge_generated.h -Force

python .\build.py --portable --flutter --skip-portable-pack --hwcodec --vram
if ($LASTEXITCODE -ne 0) { throw "build.py a échoué ($LASTEXITCODE)" }

$sortie = "$racine\af-remote-windows"
if (Test-Path $sortie) { Remove-Item $sortie -Recurse -Force }
Copy-Item "$depot\flutter\build\windows\x64\runner\Release" $sortie -Recurse
# Le programme porte le nom de l'application : l'installateur (--silent-install) attend « AF-Remote.exe »
# et bloque sur une fenêtre d'erreur invisible si le fichier s'appelle encore « rustdesk.exe ».
Move-Item "$sortie\rustdesk.exe" "$sortie\AF-Remote.exe" -Force

# Mode confidentialité (écran du poste masqué), comme la version officielle de RustDesk :
# - WindowInjection.dll (mode 1, sans pilote) : construit une fois depuis rustdesk-org/RustDeskTempTopMostWindow,
#   au commit utilisé par la CI de RustDesk 1.5.3 ;
# - pilote d'écran virtuel usbmmidd_v2 (mode 2) : téléchargé une fois.
# Gardés dans C:\dev\af-outils et recopiés à chaque compilation.
$outils = "$racine\af-outils"
New-Item -ItemType Directory -Force -Path $outils | Out-Null
# Écran affiché pendant le masque : image AF-Remote en français (af/ecran-masque.png), intégrée au composant à la place
# de l'image anglaise d'origine. Le composant est reconstruit quand l'image change (empreinte dans le chemin).
$image = "$depot\af\ecran-masque.png"
$empreinteImage = (Get-FileHash $image -Algorithm SHA256).Hash.Substring(0, 12)
$dll = "$outils\WindowInjection\$empreinteImage\WindowInjection.dll"
if (-not (Test-Path $dll)) {
  Write-Host "Construction de WindowInjection.dll (image $empreinteImage)…"
  $src = "$outils\RustDeskTempTopMostWindow"
  if (-not (Test-Path $src)) { git clone https://github.com/rustdesk-org/RustDeskTempTopMostWindow $src }
  git -C $src fetch --all
  git -C $src checkout -f ecd8d6a139eee76845ea66423fb739af450fda90
  # img.cpp : tableau d'octets de l'image (même forme que l'original : g_img et g_imgLen)
  $octets = [IO.File]::ReadAllBytes($image)
  $lignes = New-Object System.Text.StringBuilder
  [void]$lignes.AppendLine('#include "pch.h"')
  [void]$lignes.AppendLine('#include "./img.h"')
  [void]$lignes.AppendLine('')
  [void]$lignes.AppendLine('const unsigned char g_img[] = {')
  for ($i = 0; $i -lt $octets.Length; $i += 20) {
    $fin = [Math]::Min($i + 20, $octets.Length) - 1
    [void]$lignes.AppendLine((($octets[$i..$fin] | ForEach-Object { '0x{0:x2}' -f $_ }) -join ', ') + ',')
  }
  [void]$lignes.AppendLine('};')
  [void]$lignes.AppendLine('const long long g_imgLen = sizeof(g_img);')
  [IO.File]::WriteAllText("$src\WindowInjection\img.cpp", $lignes.ToString())
  $vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
  $msbuild = & $vswhere -latest -products * -requires Microsoft.Component.MSBuild -find "MSBuild\**\Bin\MSBuild.exe" | Select-Object -First 1
  if (-not $msbuild) { throw "MSBuild introuvable (Visual Studio Build Tools)." }
  # Le projet vise Visual Studio 2019 (v142) : on construit avec les outils de Visual Studio 2022 (v143) et le kit
  # Windows 10 installé, sans rien installer de plus sur le PC.
  & $msbuild "$src\WindowInjection\WindowInjection.vcxproj" -p:Configuration=Release -p:Platform=x64 /p:TargetVersion=Windows10 `
    /p:PlatformToolset=v143 /p:WindowsTargetPlatformVersion=10.0
  if ($LASTEXITCODE -ne 0) { throw "Construction de WindowInjection.dll : échec ($LASTEXITCODE)" }
  New-Item -ItemType Directory -Force -Path (Split-Path $dll) | Out-Null
  Copy-Item "$src\WindowInjection\x64\Release\WindowInjection.dll" $dll -Force
}
Copy-Item $dll "$sortie\WindowInjection.dll" -Force

$pilote = "$outils\usbmmidd_v2"
if (-not (Test-Path "$pilote\usbmmidd.inf")) {
  Write-Host "Téléchargement du pilote d'écran virtuel (une seule fois)…"
  $zip = "$outils\usbmmidd_v2.zip"
  Invoke-WebRequest -Uri https://github.com/rustdesk-org/rdev/releases/download/usbmmidd_v2/usbmmidd_v2.zip -OutFile $zip
  Expand-Archive $zip -DestinationPath $outils -Force
  Remove-Item -Path "$pilote\Win32" -Recurse -ErrorAction SilentlyContinue
  Remove-Item -Path "$pilote\deviceinstaller64.exe", "$pilote\deviceinstaller.exe", "$pilote\usbmmidd.bat" -ErrorAction SilentlyContinue
}
Copy-Item $pilote "$sortie\usbmmidd_v2" -Recurse -Force
# Version d'AF-Remote Windows (af/version.env : VERSION_WINDOWS, suite de 1.5.3.11700), lue par l'agent AF-Nexus
# (af-version.txt, recopié à l'installation) pour proposer les mises à jour. Passer à la suivante sur le Mac avant
# chaque publication : ./af/version.sh suivante windows
$reglages = @{}
Get-Content "$depot\af\version.env" | Where-Object { $_ -match '^(VERSION_WINDOWS|BUILD_WINDOWS)=(.+)$' } | ForEach-Object { $reglages[$Matches[1]] = $Matches[2].Trim() }
$version = $reglages['VERSION_WINDOWS']
if ($version -notmatch '^\d+\.\d+\.\d+$') { throw "af/version.env : version illisible ($version)." }
Set-Content -LiteralPath "$sortie\af-version.txt" -Value $version -Encoding ASCII
Write-Host "Version AF-Remote : $version ($($reglages['BUILD_WINDOWS'])) — à déclarer telle quelle dans License Vault"
Write-Host "Application prête : $sortie"
