#!/bin/bash
# Deploys docs/ to https://pasternak.app (Cloudflare Worker "pasternak": static pages plus the counted /download and
# /github redirects in site/src/worker.ts; site/cloudflare.config.ts, built with Vite).
# Only files tracked by git are uploaded, plus docs/appcast.xml as release.sh just wrote it, so untracked or
# ignored files (docs/specs/, .env, notes) never leave the machine. No credentials live in the repo: cf uses
# the login from `cf auth login` (stored by cf outside the repo) or CLOUDFLARE_API_TOKEN from the environment.
#   scripts/deploy-site.sh            deploy
#   scripts/deploy-site.sh --dry-run  build the upload and check it without sending anything
set -euo pipefail
cd "$(dirname "$0")/.."

git ls-files --error-unmatch docs/index.html >/dev/null 2>&1 || {
    echo "error: docs/index.html is not committed on this branch; deploying would replace the landing page." >&2
    exit 1
}

STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
git ls-files -z docs | rsync -a --from0 --files-from=- ./ "$STAGE/"
[ -f docs/appcast.xml ] && cp docs/appcast.xml "$STAGE/docs/appcast.xml"

# Refuse to publish anything that looks like a live credential (fake test keys are split, so they don't match).
if grep -rIlE 'AKIA[A-Z0-9]{16}|ghp_[A-Za-z0-9]{36}|sk-ant-[A-Za-z0-9_-]{20,}|-----BEGIN [A-Z ]*PRIVATE KEY-----|CLOUDFLARE_API_TOKEN' "$STAGE/docs"; then
    echo "error: the files above look like they contain secrets; nothing was deployed." >&2
    exit 1
fi

cd site
[ -d node_modules ] || npm ci --silent
SITE_DIR="$STAGE/docs" npx cf deploy "$@"
