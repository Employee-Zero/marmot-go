#!/bin/bash
# Run locally on a trusted release Mac. Never push source or make a release public.
set -euo pipefail
cd "$(dirname "$0")/.."
repo=Employee-Zero/marmot-go
version=$(sed -nE 's/^ +MARKETING_VERSION: "([^"]+)".*/\1/p' project.yml)
tag="v$version"
app=".build/xcode-rel/Build/Products/Release/Marmot Go.app"
dmg="dist/Marmot-Go-$version.dmg"
notes="docs/releases/$version.md"
[[ -s "$notes" ]]
python3 Orbit/Checks/release.py
python3 Orbit/Checks/basic.py
case "${1:-check}" in
  check) echo "Ready for local build: $tag"; exit 0 ;;
  build|draft) ;;
  *) echo "usage: $0 check|build|draft" >&2; exit 2 ;;
esac
[[ -z "$(git status --porcelain)" ]]
[[ "$(git rev-parse HEAD)" = "$(git rev-parse "$tag^{commit}")" ]]
: "${OMNI_TEAM_ID:?Set the Marmot Go Apple signing team}"
: "${MARMOT_NOTARY_PROFILE:?Set the notarytool profile}"
xcodegen generate
Scripts/build-app.sh Release CODE_SIGN_IDENTITY="Developer ID Application" CODE_SIGN_STYLE=Manual \
    DEVELOPMENT_TEAM="$OMNI_TEAM_ID" PROVISIONING_PROFILE_SPECIFIER= OTHER_CODE_SIGN_FLAGS=--timestamp
python3 Orbit/Checks/release.py "$app"
Scripts/notarize.sh "$MARMOT_NOTARY_PROFILE" "$app" "$version"
hdiutil verify "$dmg"
(cd dist && shasum -a 256 "Marmot-Go-$version.dmg" >"Marmot-Go-$version.dmg.sha256")
if [[ "$1" = draft ]]; then
  [[ "$(gh api "repos/$repo/commits/$tag" --jq .sha)" = "$(git rev-parse HEAD)" ]]
  gh release create "$tag" "$dmg" "$dmg.sha256" --repo "$repo" --verify-tag --draft \
    --title "Marmot Go $version" --notes-file "$notes"
fi
