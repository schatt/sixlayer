#!/usr/bin/env bash
# After a next-sourced release, main must be merged back into next so the tag
# is an ancestor of the integration line.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LIB="${SCRIPT_DIR}/lib/release_next_back_merge.sh"
RELEASE_SCRIPT="${SCRIPT_DIR}/release-process.sh"
PASS=0
FAIL=0

assert_eq() {
    local got="$1" want="$2" label="$3"
    if [ "$got" = "$want" ]; then
        echo "✅ $label"
        PASS=$((PASS + 1))
    else
        echo "❌ $label"
        echo "   got:  $got"
        echo "   want: $want"
        FAIL=$((FAIL + 1))
    fi
}

assert_true() {
    local label="$1"
    shift
    if "$@"; then
        echo "✅ $label"
        PASS=$((PASS + 1))
    else
        echo "❌ $label"
        FAIL=$((FAIL + 1))
    fi
}

assert_false() {
    local label="$1"
    shift
    if "$@"; then
        echo "❌ $label (expected false)"
        FAIL=$((FAIL + 1))
    else
        echo "✅ $label"
        PASS=$((PASS + 1))
    fi
}

assert_contains() {
    local haystack="$1"
    local needle="$2"
    local label="$3"
    if printf '%s' "$haystack" | grep -Fq -- "$needle"; then
        echo "✅ $label"
        PASS=$((PASS + 1))
    else
        echo "❌ $label"
        echo "   expected to contain: $needle"
        FAIL=$((FAIL + 1))
    fi
}

echo "=== test_release_next_back_merge ==="

if [ ! -f "$LIB" ]; then
    echo "❌ missing $LIB"
    exit 1
fi

# shellcheck source=lib/release_next_back_merge.sh
source "$LIB"

assert_true "next is the integration line that needs a back-merge" \
    release_source_needs_next_back_merge "next"
assert_false "b* release-prep does not use the next back-merge path" \
    release_source_needs_next_back_merge "b9/b9.0.1"
assert_false "legacy flat prep branch does not use the next back-merge path" \
    release_source_needs_next_back_merge "b9.0.1"
assert_false "wip source branch does not merge main into that wip branch" \
    release_source_needs_next_back_merge "wip/712-release-8.8.2"
assert_false "main does not use the next back-merge helper" \
    release_source_needs_next_back_merge "main"

WORKDIR="$(mktemp -d "${TMPDIR:-/tmp}/release-next-back-merge.XXXXXX")"
cleanup() { rm -rf "$WORKDIR"; }
trap cleanup EXIT

ORIGIN="${WORKDIR}/origin.git"
REPO="${WORKDIR}/repo"
git init -q --bare "$ORIGIN"
git init -q "$REPO"
git -C "$REPO" remote add origin "$ORIGIN"
git -C "$REPO" config user.email "release-test@example.com"
git -C "$REPO" config user.name "Release Test"
git -C "$REPO" checkout -q -b main
echo "seed" > "${REPO}/README.md"
git -C "$REPO" add README.md
git -C "$REPO" commit -q -m "Seed"
git -C "$REPO" branch next
git -C "$REPO" remote add all "$ORIGIN"
git -C "$REPO" push -q -u origin main
git -C "$REPO" push -q origin next
git -C "$REPO" push -q all main
git -C "$REPO" push -q all next

# Simulate the release-script publish: merge next into main, tag, leave next behind.
git -C "$REPO" checkout -q next
echo "release-docs" >> "${REPO}/README.md"
git -C "$REPO" add README.md
git -C "$REPO" commit -q -m "Release docs on next"
NEXT_TIP="$(git -C "$REPO" rev-parse next)"
git -C "$REPO" checkout -q main
git -C "$REPO" merge -q --no-ff next -m "Merge next for release v9.0.1"
git -C "$REPO" tag -a "v9.0.1" -m "Release v9.0.1"
TAG_SHA="$(git -C "$REPO" rev-parse v9.0.1^{})"
git -C "$REPO" checkout -q next

assert_eq "$(git -C "$REPO" rev-parse next)" "$NEXT_TIP" \
    "fixture: next is still the pre-release tip"
assert_false "fixture: tag is not yet an ancestor of next" \
    git -C "$REPO" merge-base --is-ancestor "$TAG_SHA" next

set +e
(
    cd "$REPO"
    release_merge_main_into_next_after_publish "9.0.1"
)
HELPER_RC=$?
set -e
assert_eq "$HELPER_RC" "0" "back-merge helper succeeds after a next-sourced publish"

assert_eq "$(git -C "$REPO" branch --show-current)" "next" \
    "back-merge leaves the checkout on next"
assert_true "release tag is an ancestor of next after back-merge" \
    git -C "$REPO" merge-base --is-ancestor "$TAG_SHA" next

PARENT_COUNT="$(git -C "$REPO" rev-list --parents -n 1 next | awk '{print NF-1}')"
assert_eq "$PARENT_COUNT" "2" "back-merge onto next is --no-ff (two parents)"
assert_eq "$(git -C "$REPO" rev-parse next^1)" "$NEXT_TIP" \
    "first parent of the back-merge is the previous next tip"
SECOND_PARENT="$(git -C "$REPO" rev-parse -q --verify next^2 || true)"
assert_eq "$SECOND_PARENT" "$TAG_SHA" \
    "second parent of the back-merge is the release tag commit"

assert_eq "$(git -C "$REPO" rev-parse all/next)" "$(git -C "$REPO" rev-parse next)" \
    "back-merge pushes next to remote all"

# Idempotent: already-reconciled next stays successful and still contains the tag.
set +e
(
    cd "$REPO"
    release_merge_main_into_next_after_publish "9.0.1"
)
HELPER_RC=$?
set -e
assert_eq "$HELPER_RC" "0" "back-merge helper is safe to re-run"
assert_true "tag remains an ancestor of next after re-run" \
    git -C "$REPO" merge-base --is-ancestor "$TAG_SHA" next

if grep -Fq -- "lib/release_next_back_merge.sh" "$RELEASE_SCRIPT"; then
    echo "✅ release-process.sh sources the next back-merge helper"
    PASS=$((PASS + 1))
else
    echo "❌ release-process.sh sources the next back-merge helper"
    FAIL=$((FAIL + 1))
fi
if grep -Fq -- "release_merge_main_into_next_after_publish" "$RELEASE_SCRIPT"; then
    echo "✅ release-process.sh calls the next back-merge helper"
    PASS=$((PASS + 1))
else
    echo "❌ release-process.sh calls the next back-merge helper"
    FAIL=$((FAIL + 1))
fi
if grep -Fq -- "release_source_needs_next_back_merge" "$RELEASE_SCRIPT"; then
    echo "✅ release-process.sh gates the back-merge on the source branch"
    PASS=$((PASS + 1))
else
    echo "❌ release-process.sh gates the back-merge on the source branch"
    FAIL=$((FAIL + 1))
fi

echo ""
echo "Results: $PASS passed, $FAIL failed"
if [ "$FAIL" -gt 0 ]; then
    exit 1
fi
exit 0
