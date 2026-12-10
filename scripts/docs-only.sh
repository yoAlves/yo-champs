#!/usr/bin/env bash
# Decides whether a change set touches only documentation paths.
# Fail-closed: anything that cannot be proven docs-only runs the full gate.
# CI reads the result from $GITHUB_OUTPUT as docs_only=true|false.
set -euo pipefail

zero_sha="0000000000000000000000000000000000000000"
repo="$(git rev-parse --show-toplevel)"
docs_only=false
reason="event ${EVENT_NAME:-<unset>} has no base; full gate"

case "${EVENT_NAME:-}" in
    pull_request)
        base="${BASE_SHA:-}"
        range="${base}...HEAD"
        reason="no base sha for pull request; full gate"
        ;;
    push)
        base="${BEFORE_SHA:-}"
        range="${base}..HEAD"
        reason="no before sha for push; full gate"
        ;;
    *)
        base=""
        range=""
        ;;
esac

if [ -n "$base" ] && [ "$base" != "$zero_sha" ] \
    && git -C "$repo" cat-file -e "${base}^{commit}" 2>/dev/null; then
    changed="$(git -C "$repo" -c core.quotePath=false diff --name-only --no-renames "$range")"
    if ! printf '%s' "$changed" | grep -vE '^(docs/|reports/|research_notes/|[^/]+\.md$|LICENSE$)' >/dev/null; then
        docs_only=true
    fi
    reason="$(printf '%s' "$changed" | grep -c '' || true) changed path(s), base ${base:0:7}"
elif [ "$base" = "$zero_sha" ]; then
    reason="all-zero base; full gate"
elif [ -n "$base" ]; then
    reason="base ${base:0:7} not fetched; full gate"
fi

printf 'docs-only: %s (%s)\n' "$docs_only" "$reason" >&2

if [ -n "${GITHUB_OUTPUT:-}" ]; then
    printf 'docs_only=%s\n' "$docs_only" >>"$GITHUB_OUTPUT"
else
    printf 'docs_only=%s\n' "$docs_only"
fi
