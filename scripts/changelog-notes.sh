#!/bin/bash
# Prints the CHANGELOG.md section for a version (used as GitHub release notes).
#   scripts/changelog-notes.sh 1.0.3
set -euo pipefail
cd "$(dirname "$0")/.."
awk -v v="$1" '/^## /{p = ($2 == v)} p && !/^## /' CHANGELOG.md | sed -e '/./,$!d'
