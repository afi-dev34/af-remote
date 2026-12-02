# AF-Remote : préparation (une fois) du PC de compilation Windows.
# Reprend la recette de la CI RustDesk 1.5.3 pour Windows x64 (.github/workflows/flutter-build.yml) :
# LLVM 15.0.6, Rust 1.75 (+ stable pour le générateur du pont), Flutter 3.24.5 avec le moteur RustDesk et son
# correctif, vcpkg au commit de la CI (bibliothèques en x64-windows-static), flutter_rust_bridge_codegen 1.80.1.
# Tout est rangé dans C:\dev (sauf LLVM) ; relançable sans risque : chaque étape déjà faite est sautée.
# Prérequis : Visual Studio Build Tools 2022 avec les outils C++ (MSVC x64/x86, SDK Windows), Git, Python 3.
$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"
$racine = "C:\dev"
$FLUTTER_VERSION = "3.24.5"
$RUST_VERSION = "1.75"
$LLVM_VERSION = "15.0.6"
$VCPKG_COMMIT = "9e593bb18ea69cc5095e012465dcd675a822ed0d"
$depot = "$racine\af-remote"

function Etape($t) { Write-Host ""; Write-Host "=== $(Get-Date -Format HH:mm:ss) $t" }
New-Item -ItemType Directory -Force $racine | Out-Null
$env:RUSTUP_HOME = "$racine\rustup"; $env:CARGO_HOME = "$racine\cargo"; $env:PUB_CACHE = "$racine\pub-cache"
$env:Path = "$racine\cargo\bin;$racine\flutter\bin;C:\Program Files\LLVM\bin;$env:Path"
foreach ($v in "RUSTUP_HOME", "CARGO_HOME", "PUB_CACHE") { [Environment]::SetEnvironmentVariable($v, (Get-Item "env:$v").Value, "User") }

Etape "Outils C++ de Visual Studio"
$vsw = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$vs = & $vsw -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (-not $vs) {
  $chemin = & $vsw -products * -property installationPath | Select-Object -First 1
  & "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vs_installer.exe" modify --installPath $chemin `
    --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended --quiet --norestart | Out-Null
  Start-Sleep 5
  Get-Process vs_installer*, setup -ErrorAction SilentlyContinue | Wait-Process
}
Write-Host "Visual Studio : $(& $vsw -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath)"

Etape "LLVM $LLVM_VERSION"
if (-not (Test-Path "C:\Program Files\LLVM\bin\libclang.dll")) {
  Invoke-WebRequest "https://github.com/llvm/llvm-project/releases/download/llvmorg-$LLVM_VERSION/LLVM-$LLVM_VERSION-win64.exe" -OutFile "$racine\llvm.exe"
  Start-Process "$racine\llvm.exe" -ArgumentList "/S" -Wait
  Remove-Item "$racine\llvm.exe"
}
[Environment]::SetEnvironmentVariable("LIBCLANG_PATH", "C:\Program Files\LLVM\bin", "User")
Write-Host (& "C:\Program Files\LLVM\bin\clang.exe" --version | Select-Object -First 1)

Etape "Rust $RUST_VERSION (+ stable)"
if (-not (Test-Path "$racine\cargo\bin\rustup.exe")) {
  Invoke-WebRequest "https://static.rust-lang.org/rustup/dist/x86_64-pc-windows-msvc/rustup-init.exe" -OutFile "$racine\rustup-init.exe"
  & "$racine\rustup-init.exe" -y --no-modify-path --profile minimal --default-toolchain $RUST_VERSION
  Remove-Item "$racine\rustup-init.exe"
}
rustup toolchain install $RUST_VERSION --profile minimal --component rustfmt
rustup toolchain install stable --profile minimal
rustup default $RUST_VERSION
rustc --version

Etape "Générateur du pont Rust-Flutter (flutter_rust_bridge_codegen 1.80.1)"
if (-not (Test-Path "$racine\cargo\bin\flutter_rust_bridge_codegen.exe")) {
  cargo +stable install flutter_rust_bridge_codegen --version 1.80.1 --features "uuid" --locked
}

Etape "Flutter $FLUTTER_VERSION, moteur RustDesk et correctif"
if (-not (Test-Path "$racine\flutter\bin\flutter.bat")) {
  Invoke-WebRequest "https://storage.googleapis.com/flutter_infra_release/releases/stable/windows/flutter_windows_$FLUTTER_VERSION-stable.zip" -OutFile "$racine\flutter.zip"
  Expand-Archive "$racine\flutter.zip" -DestinationPath $racine
  Remove-Item "$racine\flutter.zip"
  git config --global --add safe.directory "C:/dev/flutter"
  flutter config --no-analytics | Out-Null
  flutter precache --windows
  Invoke-WebRequest "https://github.com/rustdesk/engine/releases/download/main/windows-x64-release.zip" -OutFile "$racine\moteur.zip"
  Expand-Archive "$racine\moteur.zip" -DestinationPath "$racine\moteur"
  Copy-Item "$racine\moteur\*" "$racine\flutter\bin\cache\artifacts\engine\windows-x64-release\" -Recurse -Force
  Remove-Item "$racine\moteur.zip", "$racine\moteur" -Recurse
}

Etape "Dépôt AF-Remote (branche dev)"
if (-not (Test-Path "$depot\.git")) {
  git clone --branch dev --recurse-submodules https://github.com/afi-dev34/af-remote.git $depot
}
git config --global --add safe.directory "C:/dev/af-remote"
Push-Location "$racine\flutter"
if (-not (git status --porcelain | Select-String "dropdown_menu")) {
  git apply "$depot\.github\patches\flutter_3.24.4_dropdown_menu_enableFilter.diff"
}
Pop-Location

Etape "vcpkg ($VCPKG_COMMIT) et bibliothèques x64-windows-static (long)"
if (-not (Test-Path "$racine\vcpkg\vcpkg.exe")) {
  git clone https://github.com/microsoft/vcpkg.git "$racine\vcpkg"
  Push-Location "$racine\vcpkg"; git checkout $VCPKG_COMMIT; .\bootstrap-vcpkg.bat -disableMetrics; Pop-Location
}
[Environment]::SetEnvironmentVariable("VCPKG_ROOT", "$racine\vcpkg", "User")
$env:VCPKG_ROOT = "$racine\vcpkg"
$env:VCPKG_DEFAULT_HOST_TRIPLET = "x64-windows-static"
Push-Location $depot
& "$racine\vcpkg\vcpkg.exe" install --triplet x64-windows-static --x-install-root="$racine\vcpkg\installed"
Pop-Location

Etape "Préparation terminée"
