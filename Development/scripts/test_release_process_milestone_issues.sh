#!/usr/bin/env bash
# Release Step 4.5 must query milestone issues server-side (#753).
#
# The previous pattern fetched the first page of /issues?state=all and filtered
# client-side, undercounting milestones whose members are not in that page.
#
# Refs #753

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

assert_not_contains() {
    local haystack="$1"
    local needle="$2"
    local label="$3"
    if printf '%s' "$haystack" | grep -Fq -- "$needle"; then
        echo "❌ $label"
        echo "   must not contain: $needle"
        FAIL=$((FAIL + 1))
    else
        echo "✅ $label"
        PASS=$((PASS + 1))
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

echo "=== test_release_process_milestone_issues (#753) ==="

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

# Forbidden: unpaginated /issues?state=all with client-side milestone select
assert_not_contains "$MILESTONE_BLOCK" \
    'issues?state=all"' \
    "does not fetch unfiltered /issues?state=all for milestone membership"

assert_not_contains "$MILESTONE_BLOCK" \
    'select(.milestone != null and .milestone.number' \
    "does not filter milestone membership client-side from a global issues page"

# Required: server-side milestone scoping (gh issue list --milestone or API milestone=)
if printf '%s' "$MILESTONE_BLOCK" | grep -Eq -- 'gh issue list .*--milestone|issues\?[^"]*milestone='; then
    echo "✅ queries milestone issues with a server-side milestone filter"
    PASS=$((PASS + 1))
else
    echo "❌ queries milestone issues with a server-side milestone filter"
    echo "   expected gh issue list --milestone … or issues?…milestone="
    FAIL=$((FAIL + 1))
fi

# State comparisons in the script are lowercase ("closed"); ensure downcasing if needed
assert_contains "$MILESTONE_BLOCK" \
    'ascii_downcase' \
    "normalizes issue state to lowercase for closed/open counting"

echo
echo "Passed: $PASS  Failed: $FAIL"
if [ "$FAIL" -ne 0 ]; then
    exit 1
fi
