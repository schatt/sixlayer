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

# Milestone object lookup line (not the later issue-list / comments)
LOOKUP_LINE="$(
    printf '%s\n' "$MILESTONE_BLOCK" | grep -E 'MILESTONE_DATA=\$\(gh api' | head -n 1 || true
)"
assert_true "milestone lookup assignment found" test -n "$LOOKUP_LINE"

if printf '%s' "$LOOKUP_LINE" | grep -Fq -- '--paginate'; then
    echo "✅ milestone lookup uses gh api --paginate"
    PASS=$((PASS + 1))
else
    echo "❌ milestone lookup uses gh api --paginate"
    echo "   found: $LOOKUP_LINE"
    FAIL=$((FAIL + 1))
fi

if printf '%s' "$LOOKUP_LINE" | grep -Eq -- 'milestones\?[^"]*state=all'; then
    echo "✅ milestone lookup includes state=all"
    PASS=$((PASS + 1))
else
    echo "❌ milestone lookup includes state=all"
    echo "   found: $LOOKUP_LINE"
    FAIL=$((FAIL + 1))
fi

echo
echo "Passed: $PASS  Failed: $FAIL"
if [ "$FAIL" -ne 0 ]; then
    exit 1
fi
