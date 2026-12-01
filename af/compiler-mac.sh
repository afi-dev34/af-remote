#!/bin/bash
# AF-Remote : compilation de l'application Mac (Apple Silicon, macOS 15.6 minimum) sur le Mac de développement.
# Prérequis (une fois) : Homebrew llvm, gnu-sed, libsodium, create-dmg ; Flutter 3.44.9 dans ~/development ;
# rustup 1.81 ; flutter_rust_bridge_codegen 1.80.1 ; vcpkg dans ~/vcpkg (commit de .github/workflows/flutter-build.yml).
# Reprend la recette de la CI RustDesk (macOS arm64) ; les adaptations Flutter 3.44 sont appliquées le temps de la
# compilation puis annulées, pour garder le code proche de RustDesk.
set -euo pipefail
cd "$(dirname "$0")/.."
FLUTTER="$HOME/development/flutter-3.44.9"
export PATH="$FLUTTER/bin:$(brew --prefix gnu-sed)/libexec/gnubin:$HOME/.cargo/bin:$PATH"
export RUSTUP_TOOLCHAIN=1.81 VCPKG_ROOT="$HOME/vcpkg" MACOSX_DEPLOYMENT_TARGET=15.6
export LIBCLANG_PATH="$(brew --prefix llvm)/lib" SODIUM_LIB_DIR="$(brew --prefix libsodium)/lib"
# Équipe AF Informatique (44FU68GSQ3) : certificat de développement pour les essais
IDENTITE="${IDENTITE:-Apple Development: ALEXANDRE VILLEMIN-FAIVRE (NS29QV4547)}"
# Fichiers touchés par les adaptations Flutter 3.44 : copiés AVANT, remis tels quels APRÈS (modifications en cours
# comprises ; ne jamais les reprendre depuis Git, qui effacerait le travail non enregistré).
TEMPORAIRES="flutter/lib/common.dart flutter/pubspec.yaml flutter/pubspec.lock flutter/macos/Podfile.lock flutter/macos/Runner.xcodeproj/xcshareddata/xcschemes/Runner.xcscheme"
SAUVEGARDE="$(mktemp -d)"
for f in $TEMPORAIRES; do mkdir -p "$SAUVEGARDE/$(dirname "$f")"; cp -p "$f" "$SAUVEGARDE/$f"; done
trap 'for f in $TEMPORAIRES; do cp -p "$SAUVEGARDE/$f" "$f"; done; rm -rf "$SAUVEGARDE"' EXIT

# Correctif du moteur Flutter (https://github.com/flutter/flutter/issues/133533), comme la CI RustDesk
sed -i -e 's/^\(\s*\)_setFramesEnabledState(false);/\1\/\/_setFramesEnabledState(false);/' "$FLUTTER/packages/flutter/lib/src/scheduler/binding.dart"
flutter config --no-enable-swift-package-manager >/dev/null
bash .github/patches/apply_flutter_3.44_source_patches.sh >/dev/null
(cd flutter && flutter pub get >/dev/null)
flutter_rust_bridge_codegen --rust-input ./src/flutter_ffi.rs --dart-output ./flutter/lib/generated_bridge.dart \
  --c-output ./flutter/macos/Runner/bridge_generated.h
cp ./flutter/macos/Runner/bridge_generated.h ./flutter/ios/Runner/bridge_generated.h
(cd flutter/macos && pod install >/dev/null)
python3 ./build.py --flutter --hwcodec --unix-file-copy-paste

# Signature cohérente de tous les modules (sinon macOS refuse de les charger)
APP=flutter/build/macos/Build/Products/Release/AF-Remote.app
for f in "$APP"/Contents/Frameworks/*.framework "$APP"/Contents/Frameworks/*.dylib "$APP"/Contents/MacOS/service; do
  codesign --force --timestamp=none -s "$IDENTITE" --options runtime "$f"
done
codesign --force --timestamp=none -s "$IDENTITE" --options runtime --entitlements flutter/macos/Runner/Release.entitlements "$APP"
codesign --verify --deep --strict "$APP"
echo "Application prête : $APP"
