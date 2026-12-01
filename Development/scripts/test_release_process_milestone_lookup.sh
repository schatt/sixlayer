#!/usr/bin/env bash
# Release Step 4.5 must paginate milestone object lookup (#754).
#
# An unpaginated GET /milestones (default 30) can miss v$VERSION when it is
# not on the first page, so the release script falsely reports no milestone.
#
# Refs #754

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RELEASE_SCRIPT="${SCRIPT_DIR}/release-process.sh"
PASS=0
FAIL=0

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

echo "=== test_release_process_milestone_lookup (#754) ==="

if [ ! -f "$RELEASE_SCRIPT" ]; then
    echo "❌ release-process.sh missing at $RELEASE_SCRIPT"
    exit 1
fi

MILESTONE_BLOCK="$(
    awk '
      /Step 4\.5: Checking for resolved GitHub issues/ {capture=1}
      capture {print}
      capture && /Step 5:/ {exit}
    ' "$RELEASE_SCRIPT"
)"

assert_true "Step 4.5 block extracted" test -n "$MILESTONE_BLOCK"

# Forbidden: bare unpaginated milestones list (default page size 30)
if printf '%s' "$MILESTONE_BLOCK" | grep -Eq -- 'gh api repos/:owner/:repo/milestones[^"]*"'; then
    # Allow only if the same invocation includes --paginate
    LOOKUP_LINE="$(
        printf '%s\n' "$MILESTONE_BLOCK" | grep -E 'gh api .*milestones' | head -n 1 || true
    )"
    if printf '%s' "$LOOKUP_LINE" | grep -Fq -- '--paginate'; then
        echo "✅ milestone lookup line uses --paginate"
        PASS=$((PASS + 1))
    else
        echo "❌ milestone lookup must use gh api --paginate (not first page only)"
        echo "   found: $LOOKUP_LINE"
        FAIL=$((FAIL + 1))
    fi
elif printf '%s' "$MILESTONE_BLOCK" | grep -Eq -- 'gh api --paginate .*milestones|milestones\?[^"]*per_page='; then
    echo "✅ milestone lookup paginates /milestones"
    PASS=$((PASS + 1))
else
    echo "❌ milestone lookup paginates /milestones"
    echo "   expected gh api --paginate …/milestones (or per_page with pagination)"
    FAIL=$((FAIL + 1))
fi

assert_contains "$MILESTONE_BLOCK" \
    'state=all' \
    "milestone lookup includes state=all so closed milestones are still findable"

echo
echo "Passed: $PASS  Failed: $FAIL"
if [ "$FAIL" -ne 0 ]; then
    exit 1
fi
