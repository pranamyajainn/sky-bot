#!/bin/sh
# Publish a Skybot update that installed copies offer in a popup.
#
#   scripts/skybot_release.sh 0.3.2 "What changed, in one line"
#
# Steps: set the version → build and check Skybot.dmg (signed with your Apple
# Development certificate, so macOS keeps the app's permissions) → write the
# update manifest and sign it with the private update key → commit, tag, push →
# create the GitHub release on pranamyajainn/sky-bot with the three files.
#
# The private key stays in ~/.skybot-release/update-key.pem. Never commit it.
# Losing it means installed copies can no longer verify updates: keep a copy
# in your password manager.
set -eu

VERSION="${1:?usage: scripts/skybot_release.sh X.Y.Z \"notes\"}"
NOTES="${2:-Skybot $VERSION}"
REPO="pranamyajainn/sky-bot"
KEY="${SKYBOT_UPDATE_KEY:-$HOME/.skybot-release/update-key.pem}"
export FREEFALL_SIGN_ID="${FREEFALL_SIGN_ID:-Apple Development: Pranamya Jain (UDN7F8ZXV7)}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PY="$ROOT/.venv/bin/python"
cd "$ROOT"

echo "$VERSION" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' || { echo "version must be X.Y.Z" >&2; exit 1; }
[ -f "$KEY" ] || { echo "no update key at $KEY" >&2; exit 1; }
[ -z "$(git status --porcelain)" ] || { echo "commit or stash your changes first" >&2; exit 1; }
[ "$(git branch --show-current)" = main ] || { echo "release from main" >&2; exit 1; }
git rev-parse -q --verify "refs/tags/v$VERSION" >/dev/null && { echo "v$VERSION already exists" >&2; exit 1; }

FILES="app/Resources/Freefall-Info.plist app/Sources/FreefallCore/Protocol.swift src/freefall/__init__.py pyproject.toml clients/Cargo.toml clients/Cargo.lock clients/windows/packaging/build-msi.ps1 clients/windows/packaging/check-msi.ps1"
# Any failure before the commit puts the version files back, so a fixed run can start again.
COMMITTED=0
trap '[ "$COMMITTED" = 1 ] || git checkout -- $FILES' EXIT

echo "==> Version $VERSION"
BUILD=$(( $(plutil -extract CFBundleVersion raw app/Resources/Freefall-Info.plist) + 1 ))
plutil -replace CFBundleShortVersionString -string "$VERSION" app/Resources/Freefall-Info.plist
plutil -replace CFBundleVersion -string "$BUILD" app/Resources/Freefall-Info.plist
sed -i '' "s/public static let version = \".*\"/public static let version = \"$VERSION\"/" app/Sources/FreefallCore/Protocol.swift
sed -i '' "s/^__version__ = \".*\"/__version__ = \"$VERSION\"/" src/freefall/__init__.py
sed -i '' "s/^version = \".*\"/version = \"$VERSION\"/" pyproject.toml
scripts/set_client_version.py "$VERSION"  # Windows/Linux clients carry the same version (tests/test_version.py)
grep -q "public static let version = \"$VERSION\"" app/Sources/FreefallCore/Protocol.swift || { echo "could not set the version in Protocol.swift" >&2; exit 1; }

scripts/build_dmg.sh --check

echo "==> Signed update manifest"
MNT="$(mktemp -d)"
hdiutil attach -readonly -nobrowse -mountpoint "$MNT" dist/Skybot.dmg >/dev/null
TEAM="$(codesign -dv "$MNT/Skybot.app" 2>&1 | sed -n 's/^TeamIdentifier=//p')"
GOT="$(plutil -extract CFBundleShortVersionString raw "$MNT/Skybot.app/Contents/Info.plist")"
hdiutil detach -quiet "$MNT"
[ "$GOT" = "$VERSION" ] || { echo "the DMG holds $GOT, not $VERSION" >&2; exit 1; }
echo "$TEAM" | grep -Eq '^[A-Z0-9]{10}$' || { echo "the app has no team ID; is FREEFALL_SIGN_ID right?" >&2; exit 1; }
"$PY" -I - "$VERSION" "$TEAM" "$KEY" "$REPO" <<'EOF'
import base64, datetime, hashlib, json, sys, pathlib
from cryptography.hazmat.primitives.serialization import load_pem_private_key
sys.path.insert(0, "src")
from freefall import update

version, team, key, repo = sys.argv[1:5]
dmg = pathlib.Path("dist/Skybot.dmg").read_bytes()
manifest = json.dumps({
    "schema": 1, "version": version, "tag": f"v{version}",
    "published": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    "notes_url": f"https://github.com/{repo}/releases/tag/v{version}",
    "assets": {"macos-arm64": {"name": "Skybot.dmg", "sha256": hashlib.sha256(dmg).hexdigest(),
                               "size": len(dmg), "team_id": team}},
}, indent=2).encode() + b"\n"
sig = base64.b64encode(load_pem_private_key(pathlib.Path(key).read_bytes(), None).sign(manifest)) + b"\n"
# The same checks an installed copy runs, with the key shipped in this build.
update.parse_manifest(manifest)
update.verify_signature(manifest, sig, update.load_keys(None))
pathlib.Path("dist", update.MANIFEST_NAME).write_bytes(manifest)
pathlib.Path("dist", update.SIGNATURE_NAME).write_bytes(sig)
print("   manifest signed and verified")
EOF

echo "==> Commit, tag, push, release"
git add $FILES
git commit -qm "Release Skybot $VERSION" -m "$NOTES"
COMMITTED=1
git tag "v$VERSION"
git push -q origin main "v$VERSION"
# If this step fails, the tag is already pushed: run this same gh command again by hand.
gh release create "v$VERSION" --repo "$REPO" --title "Skybot $VERSION" --notes "$NOTES" \
  dist/Skybot.dmg dist/freefall-update.json dist/freefall-update.json.sig
shasum -a 256 dist/Skybot.dmg
