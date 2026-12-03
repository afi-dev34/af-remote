#!/bin/bash
# AF-Remote : compilation de l'application Mac (Apple Silicon, macOS 15.6 minimum) sur le Mac de développement.
#   ./af/compiler-mac.sh            essai : signée avec le certificat de développement
#   ./af/compiler-mac.sh --archive  distribution : signée Developer ID, archivée au format Xcode, envoyée à la
#                                   notarisation avec le compte Apple de Xcode (comme « Direct Distribution »), puis
#                                   .zip (Sparkle) et .dmg déposés sur le Bureau, prêts pour License Vault.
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
ARCHIVE=0
[ "${1:-}" = "--archive" ] && ARCHIVE=1
# Équipe AF Informatique (44FU68GSQ3) : certificat de développement pour les essais, Developer ID pour distribuer
EQUIPE=44FU68GSQ3
if [ "$ARCHIVE" = 1 ]; then
  IDENTITE="${IDENTITE:-Developer ID Application: ALEXANDRE VILLEMIN-FAIVRE ($EQUIPE)}"
  HORODATAGE=--timestamp
else
  IDENTITE="${IDENTITE:-Apple Development: ALEXANDRE VILLEMIN-FAIVRE (NS29QV4547)}"
  HORODATAGE=--timestamp=none
fi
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

APP=flutter/build/macos/Build/Products/Release/AF-Remote.app
# Numéro propre à AF-Remote, comme sous Windows : version de RustDesk + nombre de commits (augmente à chaque modification)
BASE=$(sed -n 's/^version[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' Cargo.toml | head -1)
NUMERO=$(git rev-list --count HEAD)
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $BASE" -c "Set :CFBundleVersion $NUMERO" "$APP/Contents/Info.plist"

# Sparkle : ses programmes internes d'abord (du plus profond au framework), avec notre certificat
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"
if [ -d "$SPARKLE" ]; then
  for x in "$SPARKLE"/Versions/B/XPCServices/*.xpc; do
    codesign --force $HORODATAGE -s "$IDENTITE" --options runtime --preserve-metadata=entitlements "$x"
  done
  codesign --force $HORODATAGE -s "$IDENTITE" --options runtime "$SPARKLE/Versions/B/Autoupdate"
  codesign --force $HORODATAGE -s "$IDENTITE" --options runtime "$SPARKLE/Versions/B/Updater.app"
fi
# Signature cohérente de tous les modules (sinon macOS refuse de les charger)
for f in "$APP"/Contents/Frameworks/*.framework "$APP"/Contents/Frameworks/*.dylib "$APP"/Contents/MacOS/service; do
  codesign --force $HORODATAGE -s "$IDENTITE" --options runtime "$f"
done
codesign --force $HORODATAGE -s "$IDENTITE" --options runtime --entitlements flutter/macos/Runner/Release.entitlements "$APP"
codesign --verify --deep --strict "$APP"
echo "Application prête : $APP (version $BASE, numéro $NUMERO)"

if [ "$ARCHIVE" = 1 ]; then
  # Archive au format de Xcode, dans un dossier temporaire : elle ne sert qu'à la notarisation par xcodebuild
  # (rangée dans les archives de Xcode, l'Organizer l'afficherait avec l'erreur « failed to locate app »)
  TRAVAIL="$(mktemp -d)"
  XCARCHIVE="$TRAVAIL/AF-Remote.xcarchive"
  mkdir -p "$XCARCHIVE/Products/Applications" "$XCARCHIVE/dSYMs"
  ditto "$APP" "$XCARCHIVE/Products/Applications/AF-Remote.app"
  P="$XCARCHIVE/Info.plist"
  /usr/libexec/PlistBuddy \
    -c "Add :ArchiveVersion integer 2" \
    -c "Add :CreationDate date $(date -u +'%Y-%m-%dT%H:%M:%SZ')" \
    -c "Add :Name string AF-Remote" \
    -c "Add :SchemeName string Runner" \
    -c "Add :ApplicationProperties dict" \
    -c "Add :ApplicationProperties:ApplicationPath string Applications/AF-Remote.app" \
    -c "Add :ApplicationProperties:Architectures array" \
    -c "Add :ApplicationProperties:Architectures:0 string arm64" \
    -c "Add :ApplicationProperties:CFBundleIdentifier string com.afinformatique.af-remote" \
    -c "Add :ApplicationProperties:CFBundleShortVersionString string $BASE" \
    -c "Add :ApplicationProperties:CFBundleVersion string $NUMERO" \
    -c "Add :ApplicationProperties:SigningIdentity string $IDENTITE" \
    -c "Add :ApplicationProperties:Team string $EQUIPE" \
    "$P" >/dev/null
  echo "Archive Xcode : $XCARCHIVE"

  # Notarisation avec le compte Apple de Xcode (comme « Direct Distribution »)
  cat > "$TRAVAIL/options.plist" <<FIN
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>developer-id</string>
  <key>destination</key><string>upload</string>
  <key>teamID</key><string>$EQUIPE</string>
  <key>signingStyle</key><string>manual</string>
  <key>signingCertificate</key><string>Developer ID Application</string>
</dict></plist>
FIN
  xcodebuild -exportArchive -archivePath "$XCARCHIVE" -exportOptionsPlist "$TRAVAIL/options.plist" \
    -exportPath "$TRAVAIL/envoi" -allowProvisioningUpdates 2>&1 | grep -E "EXPORT|error" || true
  echo "Envoyée à Apple : attente de la notarisation…"
  NOTARISEE=""
  for i in $(seq 1 40); do
    if xcodebuild -exportNotarizedApp -archivePath "$XCARCHIVE" -exportPath "$TRAVAIL/notarisee" >/dev/null 2>&1; then
      NOTARISEE="$TRAVAIL/notarisee/AF-Remote.app"; break
    fi
    sleep 30
  done
  [ -n "$NOTARISEE" ] || { echo "Notarisation non terminée après 20 min : relancer plus tard « xcodebuild -exportNotarizedApp »."; exit 1; }
  xcrun stapler validate "$NOTARISEE"
  spctl -a -t exec "$NOTARISEE"

  SORTIE="$HOME/Desktop/AF-Remote Mac $BASE ($NUMERO)"
  mkdir -p "$SORTIE"
  ditto -c -k --sequesterRsrc --keepParent "$NOTARISEE" "$SORTIE/AF-Remote-$BASE-$NUMERO.zip"
  create-dmg --volname "AF-Remote" --window-pos 200 120 --window-size 800 400 --icon-size 100 --app-drop-link 600 185 \
    --icon AF-Remote.app 200 190 --hide-extension AF-Remote.app "$SORTIE/AF-Remote-$BASE-$NUMERO.dmg" "$NOTARISEE" >/dev/null
  codesign -s "$IDENTITE" --timestamp "$SORTIE/AF-Remote-$BASE-$NUMERO.dmg"
  rm -rf "$TRAVAIL"
  echo "Prêt pour License Vault : $SORTIE"
  open "$SORTIE"
fi
