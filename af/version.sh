#!/bin/bash
# Version d'AF-Remote (af/version.env), commune au Mac et à Windows.
#   ./af/version.sh            affiche « 1.0.1 (1) »
#   ./af/version.sh suivante   1.0.1 (1) → 1.0.2 (2) … 1.0.9 (9) → 1.1.0 (10) … 1.9.9 → 2.0.0 ; le build augmente de 1
set -euo pipefail
FICHIER="$(dirname "$0")/version.env"
# shellcheck disable=SC1090
source "$FICHIER"
if [ "${1:-}" = "suivante" ]; then
  IFS=. read -r X Y Z <<< "$VERSION"
  Z=$((Z + 1))
  if [ "$Z" -gt 9 ]; then Z=0; Y=$((Y + 1)); fi
  if [ "$Y" -gt 9 ]; then Y=0; X=$((X + 1)); fi
  VERSION="$X.$Y.$Z"
  BUILD=$((BUILD + 1))
  sed -i '' -e "s/^VERSION=.*/VERSION=$VERSION/" -e "s/^BUILD=.*/BUILD=$BUILD/" "$FICHIER"
fi
echo "$VERSION ($BUILD)"
