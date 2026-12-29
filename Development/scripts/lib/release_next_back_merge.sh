#!/usr/bin/env bash
# After a next-sourced release, put the main tag commit back on next.
# Sourced by release-process.sh and unit tests.

# 0 when the release source branch is the integration line `next`.
release_source_needs_next_back_merge() {
    [ "${1:-}" = "next" ]
}

# Merge main into next (--no-ff) and push next to remote `all`.
# Args: released version, with or without a leading v.
release_merge_main_into_next_after_publish() {
    local version="${1:-}"
    version="${version#v}"
    if [ -z "$version" ]; then
        echo "❌ release_merge_main_into_next_after_publish requires a version" >&2
        return 1
    fi
    if ! git show-ref --verify --quiet refs/heads/next; then
        echo "❌ Local branch next not found; cannot merge main into next after v${version}" >&2
        return 1
    fi
    if ! git show-ref --verify --quiet refs/heads/main; then
        echo "❌ Local branch main not found; cannot merge main into next after v${version}" >&2
        return 1
    fi

    echo "🔀 Merging main into next after v${version} release..."
    git checkout next

    if git merge-base --is-ancestor main next; then
        echo "✅ next already contains main"
    elif git merge main --no-ff -m "Merge main into next after v${version} release"; then
        echo "✅ Merged main into next"
    else
        echo "❌ Merge main into next failed. Resolve conflicts, then: git push all next" >&2
        return 1
    fi

    if ! git push all next; then
        echo "❌ Failed to push next after merging main. Push manually: git push all next" >&2
        return 1
    fi
    echo "✅ Pushed next to all remotes"
    return 0
}
