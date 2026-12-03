#!/bin/bash
# Versions d'AF-Remote (af/version.env), une par plateforme.
#   ./af/version.sh                     affiche les deux versions
#   ./af/version.sh suivante mac        1.0.1 (1) → 1.0.2 (2) … 1.0.9 (9) → 1.1.0 (10) … 1.9.9 → 2.0.0 ; build +1
#   ./af/version.sh suivante windows    même règle pour Windows (1.5.4 → 1.5.5 …)
set -euo pipefail
FICHIER="$(dirname "$0")/version.env"
# shellcheck disable=SC1090
source "$FICHIER"
if [ "${1:-}" = "suivante" ]; then
  case "${2:-}" in
    mac) CLE=MAC ;;
    windows) CLE=WINDOWS ;;
    *) echo "Préciser la plateforme : ./af/version.sh suivante mac|windows" >&2; exit 1 ;;
  esac
  V="VERSION_$CLE"; B="BUILD_$CLE"
  IFS=. read -r X Y Z <<< "${!V}"
  Z=$((Z + 1))
  if [ "$Z" -gt 9 ]; then Z=0; Y=$((Y + 1)); fi
  if [ "$Y" -gt 9 ]; then Y=0; X=$((X + 1)); fi
  NOUVELLE="$X.$Y.$Z"; BUILD=$((${!B} + 1))
  sed -i '' -e "s/^$V=.*/$V=$NOUVELLE/" -e "s/^$B=.*/$B=$BUILD/" "$FICHIER"
  echo "${2} : $NOUVELLE ($BUILD)"
  exit 0
fi
echo "Mac : $VERSION_MAC ($BUILD_MAC) · Windows : $VERSION_WINDOWS ($BUILD_WINDOWS)"
