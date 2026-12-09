---
name: pasternak-release
description: Use when working on the Pasternak repo and asked to build a signed DMG, notarize, cut or publish a release (version bump, GitHub release, Sparkle appcast), deploy or update the pasternak.app landing page, or when codesign, notarytool, Gatekeeper, Sparkle or the Cloudflare deploy fails.
---

# Releasing Pasternak and deploying pasternak.app

Two outward-facing pipelines, both scripted. Your job is to run the scripts, check their output, and stop
before anything public unless the user said to publish.

| What | Command | Publishes? |
|---|---|---|
| Signed + notarized DMG, updated `docs/appcast.xml` | `scripts/release.sh` | No |
| Same, then GitHub release `v<version>` + site deploy | `scripts/release.sh --publish` | Yes |
| Landing page + appcast to https://pasternak.app | `scripts/deploy-site.sh` | Yes |
| Check a site deploy without sending anything | `scripts/deploy-site.sh --dry-run` | No |

Run `release.sh` in the background: notarization takes 2–15 min, sometimes hours for a new account.

## Before you start: check, don't assume

```bash
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
security find-identity -v -p codesigning   # needs "Developer ID Application: … (GYKZ4KBBBK)"
xcrun notarytool history --keychain-profile pasternak   # "No submission history" or a list = OK
cf auth whoami                              # "authenticated": true
gh auth status                              # logged in as the repo owner
swift test                                  # all green before any release
```

What only the user can do (never type passwords, tokens or app-specific passwords yourself, never paste them
into chat or files): create the Developer ID certificate, `xcrun notarytool store-credentials pasternak …`,
`cf auth login` (run it in a terminal the user sees; they approve the code in the browser), sign in to `gh`.

## Releasing a version

1. Bump `CFBundleShortVersionString` in `Resources/Info.plist` (`bundle.sh` copies it to `CFBundleVersion`), and add
   a `## <version> — <date>` section to `CHANGELOG.md` for users (what changed for them, not commit subjects).
   `release.sh --publish` uses it as the GitHub release notes (`scripts/changelog-notes.sh <version>`) and refuses
   to publish without it. For a release created by hand: `gh release create … --notes "$(scripts/changelog-notes.sh <version>)"`.
2. `swift test`, then `scripts/release.sh` (background). Read the end of its log: `spctl … accepted`,
   `Updated docs/appcast.xml`.
3. Ask the user before publishing. Then `scripts/release.sh --publish` (it rebuilds; the GitHub release is
   created before the site deploy, so the feed never points at a DMG that isn't downloadable).
4. Commit `docs/appcast.xml` and push (ask first).

Each release carries the DMG twice: `Pasternak-<version>.dmg` (the appcast points at it) and `Pasternak.dmg`,
which the site's and README's Download buttons fetch via `releases/latest/download/Pasternak.dmg`.
Creating a release by hand: upload both.

## Deploying the site

`docs/` is the site: `index.html`, `site.css`, `img/`, `assets/` (README images), `appcast.xml`. It is served by
the Cloudflare Worker `pasternak` (`site/cloudflare.config.ts`, domains pasternak.app and www). It is built with
Vite (`site/vite.config.ts`, `SITE_DIR` = the staged copy of `docs/`; run `npm ci` in `site/` once). Its only code,
`site/src/worker.ts`, counts clicks on `/download` and `/github` in Analytics Engine (dataset `pasternak_clicks`)
and redirects to GitHub; `scripts/site-stats.sh` reads the counts. `deploy-site.sh` uploads only git-tracked files under `docs/` plus the working-tree `appcast.xml`, and
aborts if anything looks like a credential. So commit landing changes first, then deploy.
It refuses to run where `docs/index.html` isn't committed — that would replace the landing with an empty site.
Release and deploy from a clean checkout that matches `origin/main` (the public branch): a site-only change
(typo on the landing) needs a commit + `deploy-site.sh`, not a new app version.
`www.pasternak.app` is redirected to `pasternak.app` (301) by a zone redirect rule, not by the Worker. The rule lives
in `site/redirect-rules.json`; after changing it, apply it with
`cf rulesets entrypoint update http_request_dynamic_redirect --zone pasternak.app --name default --rules @site/redirect-rules.json`
(this replaces every redirect rule on the zone).

## Rules that hold here

- No secrets in the repo or on the site: no tokens in config, `cf` keeps its own login outside the repo,
  `.env*` and `docs/specs/` are ignored. Before any push, grep the diff for keys and for personal data
  (emails, home paths). Commits use the GitHub noreply address set in the repo's git config.
- Fake keys in tests are split (`"AKIA" + "Z7QW…"`) so GitHub push protection and the deploy check don't fire.
  Keep new fixtures split the same way; never bypass push protection.
- Publishing (GitHub release, site deploy, push) needs the user's go-ahead in this conversation.

## When it breaks

| Symptom | Cause / fix |
|---|---|
| `0 valid identities`, codesign `unable to build chain`, `errSecInternalComponent` | Apple's Developer ID G2 intermediate is missing: user installs `DeveloperIDG2CA.cer` from apple.com/certificateauthority |
| Xcode: "only the Account Holder" though the user is Account Holder | Xcode shows the wrong team/role; create the certificate on developer.apple.com with a CSR from Keychain Access |
| `No Keychain password item found for profile: pasternak` | Notary profile missing: user runs `store-credentials` |
| Notarization `In Progress` for a long time | Normal for a new account; leave it running, check with `xcrun notarytool info <id> --keychain-profile pasternak` |
| `Library missing … different Team IDs` at launch | Hardened runtime on an ad-hoc build; `bundle.sh` only enables it with a Developer ID |
| DMG window has default layout | macOS denied Finder automation to the shell; the DMG still works |
| `GH013 … Push cannot contain secrets` | A test fixture isn't split; split it in every commit that has it, don't allow the secret |
| cf: `register a workers.dev subdomain` | Config lost `workersDev: false`/`domains`; deploy from `site/` via the script, not by hand |
| cf: not authenticated / token expired | User runs `cf auth login` in their own terminal and approves the code |
| `curl: Could not resolve host: pasternak.app` right after first deploy | Local negative DNS cache; test with `--resolve pasternak.app:443:<ip from dig @1.1.1.1>` |
