# AF-Remote : compilation de l'application Windows x64 sur le PC de compilation (préparé par af/preparer-windows.ps1).
# Reprend la recette de la CI RustDesk 1.5.3 pour Windows x64 : pont Rust-Flutter régénéré, puis
# build.py --portable --flutter --skip-portable-pack --hwcodec --vram.
# Résultat : C:\dev\af-remote-windows (dossier de l'application, à lancer ou à installer depuis l'application).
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
Write-Host "Application prête : $sortie"
