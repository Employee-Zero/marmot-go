#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
repo=Employee-Zero/marmot-go
upstream=hanxiao/omni-macos
semver='^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$'
origin=https://github.com/$repo.git

prepare() {
    local base tag version build reviewed head_version
    base=$(git rev-parse HEAD)
    tag=$(gh api "repos/$upstream/releases/latest" --jq 'select(.draft == false and .prerelease == false) | .tag_name')
    [[ "$tag" =~ $semver ]]
    release=$(gh api "repos/$repo/releases/latest" --jq 'select(.draft == false and .prerelease == false) | .tag_name')
    [[ "$release" =~ $semver ]]
    git fetch --no-tags "$origin" "refs/tags/$release:refs/tags/$release"
    git merge-base --is-ancestor "$release^{commit}" "$base"
    git fetch --no-tags "https://github.com/$upstream.git" "refs/tags/$tag:refs/marmot/upstream/$tag"
    source=$(git rev-parse "refs/marmot/upstream/$tag^{commit}")
    previous_upstream=$(cat docs/upstream-version)
    [[ "$previous_upstream" =~ $semver ]]
    head_version="$(sed -nE 's/^ +MARKETING_VERSION: "([^"]+)".*/\1/p' project.yml)"
    [[ "v$head_version" =~ $semver ]]
    if [[ "$head_version" != "${release#v}" ]]; then
        # An intentionally withdrawn release still owns its version. An unpublished
        # candidate requires finishing the verified draft before starting another release.
        if [[ "$(gh api "repos/$repo/releases/tags/v$head_version" --jq '.prerelease and (.draft | not)' 2>/dev/null)" != true ]]; then
            echo 'Main contains an unpublished candidate. See docs/upstream-maintenance.md.' >&2
            return 1
        fi
    fi
    if git merge-base --is-ancestor "$source" "$base" && [[ "$previous_upstream" = "$tag" ]]; then
        printf 'needed=false\n' >> "$GITHUB_OUTPUT"
        echo "Already tracking $tag."
        return
    fi
    git fetch --no-tags "https://github.com/$upstream.git" "refs/tags/$previous_upstream:refs/marmot/upstream/$previous_upstream"
    git merge-base --is-ancestor "refs/marmot/upstream/$previous_upstream^{commit}" "$base"
    git merge-base --is-ancestor "refs/marmot/upstream/$previous_upstream^{commit}" "$source"
    previous_version=${release#v}
    IFS=. read -r major minor patch <<< "$head_version"
    version="$major.$minor.$((patch+1))"
    git config user.name "Marmot Go Release Bot"
    git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
    if [[ "${REVIEWED:-false}" = true ]]; then
        git fetch --no-tags "$origin" "refs/heads/review/upstream-$tag"
        reviewed=$(git rev-parse 'FETCH_HEAD^{commit}')
        git merge-base --is-ancestor "$base" "$reviewed"
        git merge-base --is-ancestor "$source" "$reviewed"
        git merge --ff-only "$reviewed"
    else
        git merge --no-ff --no-commit "$source"
    fi
    # Stop on changes to the updater or release automation. A deliberate update to these goes
    # through main as ordinary maintenance, before any upstream synchronization.
    git diff --quiet "$base" -- .github/workflows Scripts/marmot-upstream.sh Orbit App/Updater.swift App/OmniApp.swift ||
        { echo 'The update changes the release pipeline or updater. Review on main is required.' >&2; return 1; }
    # Compiled assets and the Metal kernels come from the verified preceding Marmot release.
    git diff --quiet "$release^{commit}" -- App/Assets.xcassets App/AppIcon.icon Package.swift Package.resolved ||
        { echo 'Compiled resources or dependencies need review.' >&2; return 1; }
    # A maintainer must explicitly review changes that affect persisted search and model data.
    # That review permits the merge to run the tests; it does not bypass any test or release gate.
    if [[ "${REVIEWED:-false}" != true ]]; then
        git diff --quiet "$release^{commit}" -- App/AppModel.swift App/ModelDownloads.swift \
            Sources/OmniKit/{IDIndex,IndexRelocation,LexicalIndex,ModelDownloader,ModelFile,ModelPack,OmniEngine,PathTable,ReleaseDownloader,RowFile,StoreSchema,TokenTable,VectorStore,WeightStore}.swift ||
            { echo 'Index or model compatibility needs review.' >&2; return 1; }
    fi
    grep -q 'PRODUCT_BUNDLE_IDENTIFIER: com.github.employee-zero.marmot-go' project.yml
    grep -q 'appendingPathComponent("Marmot Go", isDirectory: true)' App/AppModel.swift
    command git diff --check "$base"
    build=$(sed -nE 's/^ +CURRENT_PROJECT_VERSION: "([0-9]+)".*/\1/p' project.yml)
    [[ "$build" =~ ^[0-9]+$ ]]
    python3 - "$version" "$((build+1))" <<'PY'
import re
import sys
from pathlib import Path

project = Path("project.yml")
config, n = re.subn(r'(MARKETING_VERSION: )"[^"]+"', rf'\g<1>"{sys.argv[1]}"', project.read_text(), count=1)
assert n == 1
config, n = re.subn(r'(CURRENT_PROJECT_VERSION: )"[^"]+"', rf'\g<1>"{sys.argv[2]}"', config, count=1)
assert n == 1
project.write_text(config)
PY
    printf '%s\n' "$tag" > docs/upstream-version
    if [[ ! -s "docs/releases/$version.md" ]]; then
        printf '# Marmot Go %s\n\nIncludes compatible changes from [Omni %s](https://github.com/%s/releases/tag/%s). Marmot Go keeps its independent release channel and configuration.\n\nThe disk image is ad-hoc signed. See the [installation instructions](https://github.com/%s#installation-and-updates).\n' \
            "$version" "${tag#v}" "$upstream" "$tag" "$repo" > "docs/releases/$version.md"
    fi
    git add project.yml docs/upstream-version "docs/releases/$version.md"
    git commit -m "Prepare Marmot Go $version with upstream $tag"
    git bundle create "$RUNNER_TEMP/candidate.bundle" HEAD "^$base"
    printf 'needed=true\nbase=%s\ncandidate=%s\nversion=%s\nprevious=%s\nupstream=%s\n' \
        "$base" "$(git rev-parse HEAD)" "$version" "$previous_version" "$tag" >> "$GITHUB_OUTPUT"
}

build() {
    local previous="$1" dmg="$2" scratch="$3"
    local mount="$scratch/template" bundle="$scratch/Marmot Go.app"
    mkdir -p "$mount"
    hdiutil attach -nobrowse -noautoopen -readonly -mountpoint "$mount" "$previous"
    trap "hdiutil detach $(printf '%q' "$mount") >/dev/null" EXIT
    printf '%s\n' - > "$scratch/signing-identity"
    for check in Orbit/Checks/*.py; do python3 "$check"; done
    bash Orbit/swift-build.sh tests
    # SwiftPM can compile MLX's C++ code without generating the Metal bundle.
    # MLX looks beside the executable, including inside the XCTest bundle.
    local metal="$mount/Marmot Go.app/Contents/Resources/default.metallib"
    local tests=".build/release/OmniPackageTests.xctest/Contents/MacOS"
    [[ -s "$metal" && -d "$tests" ]]
    cp "$metal" "$tests/mlx.metallib"
    cp "$metal" ".build/release/mlx.metallib"
    swift test --build-system native -c release --skip-build \
        --filter 'OmniLinkTests|VectorStoreTests|StoreUpgradeStateTests|ModelPackTests|IdentifierLookupTests|PathTableTests|RowFileTests'
    MARMOT_HOSTED_STORE_STRESS=1 swift test --build-system native -c release --skip-build \
        --filter VectorStoreFoldPersistTests
    python3 Orbit/assemble-local.py "$mount/Marmot Go.app" "$scratch" "$scratch/signing-identity"
    python3 Orbit/Checks/release.py "$bundle"
    bash Scripts/make_dmg.sh "$bundle"
    hdiutil verify "$dmg"
    mkdir -p "$scratch/install"
    hdiutil attach -nobrowse -noautoopen -readonly -mountpoint "$scratch/install" "$dmg"
    (
        trap 'hdiutil detach "$scratch/install" >/dev/null' EXIT
        [[ "$(readlink "$scratch/install/Applications")" = /Applications ]]
        python3 Orbit/Checks/release.py "$scratch/install/Marmot Go.app"
    )
    (cd "$(dirname "$dmg")" && shasum -a 256 "$(basename "$dmg")" > "$(basename "$dmg").sha256")
}

case "${1:-}" in
    prepare) prepare ;;
    build) build "$2" "$3" "$4" ;;
    *) echo 'Usage: marmot-upstream.sh prepare | build PREVIOUS_DMG OUTPUT_DMG SCRATCH' >&2; exit 2 ;;
esac
