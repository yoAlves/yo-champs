#!/usr/bin/env bash
# Deterministic checks for scripts/docs-only.sh using throwaway repositories.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT/scripts/docs-only.sh"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

zero_sha="0000000000000000000000000000000000000000"
failures=0

die() {
    echo "FAIL setup: $*"
    exit 1
}

gitq() { # dir args...; aborts the suite when git fails
    local dir="$1"
    shift
    git -C "$dir" -c user.name=test -c user.email=test@example.com \
        -c commit.gpgsign=false -c init.defaultBranch=main "$@" \
        || die "git $* in $dir"
}

# new_repo <name>: prints a repo with one base commit (README.md, docs/base.md,
# Sources/Existing.swift) tagged `base`, plus an empty `feature` branch.
new_repo() {
    local dir="$tmp/$1"
    mkdir -p "$dir/docs" "$dir/Sources"
    gitq "$dir" init -q
    printf 'base\n' >"$dir/README.md"
    printf 'base\n' >"$dir/docs/base.md"
    printf 'let x = 1\n' >"$dir/Sources/Existing.swift"
    gitq "$dir" add -A
    gitq "$dir" commit -q -m base
    gitq "$dir" tag base
    gitq "$dir" switch -q -c feature
    printf '%s\n' "$dir"
}

# change <dir> <path...>: writes, stages and commits the given paths.
change() {
    local dir="$1"
    local p
    shift
    for p in "$@"; do
        mkdir -p "$dir/$(dirname "$p")"
        printf 'change\n' >>"$dir/$p"
    done
    gitq "$dir" add -A
    gitq "$dir" commit -q -m change
}

expect() { # <name> <expected> <dir> [ENV=VALUE...]
    local name="$1" expected="$2" dir="$3"
    local out_file status out
    shift 3
    out_file="$tmp/out.$name"
    : >"$out_file"
    out="$(cd "$dir" && env GITHUB_OUTPUT="$out_file" "$@" \
        perl -e 'alarm shift; exec @ARGV or die "docs-only-test: cannot exec $ARGV[0]: $!\n"' 30 "$SCRIPT" 2>&1)"
    status=$?
    if [ "$status" -ne 0 ]; then
        echo "FAIL $name: expected exit 0, got $status"
        echo "$out"
        failures=$((failures + 1))
        return
    fi
    if ! grep -qx "docs_only=$expected" "$out_file"; then
        echo "FAIL $name: expected docs_only=$expected, got: $(cat "$out_file")"
        failures=$((failures + 1))
        return
    fi
    echo "ok   $name (docs_only=$expected)"
}

expect_failure() { # <name> <dir> [ENV=VALUE...]
    local name="$1" dir="$2"
    local status out
    shift 2
    out="$(cd "$dir" && env "$@" \
        perl -e 'alarm shift; exec @ARGV or die "docs-only-test: cannot exec $ARGV[0]: $!\n"' 30 "$SCRIPT" 2>&1)"
    status=$?
    if [ "$status" -eq 0 ]; then
        echo "FAIL $name: expected a non-zero exit"
        echo "$out"
        failures=$((failures + 1))
        return
    fi
    echo "ok   $name (exit $status)"
}

repo="$(new_repo docs)"
change "$repo" docs/a.md reports/b.md research_notes/c.md README.md ASSETS.md SECURITY.md CHANGELOG.md AGENTS.md LICENSE
expect "docs directories and root files" true "$repo" EVENT_NAME=pull_request BASE_SHA=base

repo="$(new_repo code)"
change "$repo" Package.swift
expect "code change" false "$repo" EVENT_NAME=pull_request BASE_SHA=base

repo="$(new_repo mixed)"
change "$repo" docs/a.md scripts/x.sh
expect "mixed docs and code" false "$repo" EVENT_NAME=pull_request BASE_SHA=base

repo="$(new_repo nestedmd)"
change "$repo" Tests/fixtures/case.md
expect "nested markdown is not docs-only" false "$repo" EVENT_NAME=pull_request BASE_SHA=base

repo="$(new_repo resources)"
change "$repo" Resources/Mascots/Default/manifest.json
expect "resources are not docs-only" false "$repo" EVENT_NAME=pull_request BASE_SHA=base

repo="$(new_repo workflow)"
change "$repo" .github/workflows/ci.yml
expect "workflow is not docs-only" false "$repo" EVENT_NAME=pull_request BASE_SHA=base

repo="$(new_repo config)"
change "$repo" .gitignore .gitleaks.toml opencode.jsonc
expect "repo config is not docs-only" false "$repo" EVENT_NAME=pull_request BASE_SHA=base

repo="$(new_repo renamed)"
gitq "$repo" mv Sources/Existing.swift docs/renamed.md
gitq "$repo" commit -q -m rename
expect "code renamed to docs" false "$repo" EVENT_NAME=pull_request BASE_SHA=base

repo="$(new_repo moveddoc)"
gitq "$repo" mv docs/base.md docs/moved.md
gitq "$repo" commit -q -m move
expect "doc renamed within docs" true "$repo" EVENT_NAME=pull_request BASE_SHA=base

repo="$(new_repo empty)"
expect "empty change set" true "$repo" EVENT_NAME=pull_request BASE_SHA=base

repo="$(new_repo unknownbase)"
change "$repo" docs/a.md
expect "unknown base falls back to full" false "$repo" EVENT_NAME=pull_request BASE_SHA=1111111111111111111111111111111111111111

repo="$(new_repo zerobase)"
change "$repo" docs/a.md
expect "all-zero before sha falls back to full" false "$repo" EVENT_NAME=push BEFORE_SHA="$zero_sha"

repo="$(new_repo pushdocs)"
change "$repo" docs/a.md
expect "push with docs only" true "$repo" EVENT_NAME=push BEFORE_SHA=base

repo="$(new_repo pushcode)"
change "$repo" Package.swift
expect "push with code" false "$repo" EVENT_NAME=push BEFORE_SHA=base

repo="$(new_repo unicode)"
change "$repo" "docs/ção.md"
expect "non-ascii docs path" true "$repo" EVENT_NAME=pull_request BASE_SHA=base

repo="$(new_repo dispatch)"
change "$repo" docs/a.md
expect "workflow_dispatch falls back to full" false "$repo" EVENT_NAME=workflow_dispatch

repo="$(new_repo nosha)"
change "$repo" docs/a.md
expect "missing base env falls back to full" false "$repo" EVENT_NAME=pull_request

repo="$(new_repo noevent)"
change "$repo" docs/a.md
expect "missing event falls back to full" false "$repo" BASE_SHA=base

repo="$(new_repo legacy)"
change "$repo" docs-legacy/a.md
expect "docs prefix is anchored" false "$repo" EVENT_NAME=pull_request BASE_SHA=base

repo="$(new_repo orphan)"
change "$repo" docs/a.md
gitq "$repo" switch -q --orphan other
gitq "$repo" commit -q --allow-empty -m orphan
gitq "$repo" tag orphan
gitq "$repo" switch -q feature
expect_failure "diff failure fails the job" "$repo" EVENT_NAME=pull_request BASE_SHA=orphan

repo="$(new_repo stdout)"
change "$repo" docs/a.md
out="$(cd "$repo" && env -u GITHUB_OUTPUT EVENT_NAME=pull_request BASE_SHA=base "$SCRIPT" 2>&1)"
if [[ "$out" == *"docs_only=true"* ]]; then
    echo "ok   prints to stdout without GITHUB_OUTPUT"
else
    echo "FAIL prints to stdout without GITHUB_OUTPUT"
    echo "$out"
    failures=$((failures + 1))
fi

mkdir -p "$tmp/norepo"
expect_failure "outside a git repository fails" "$tmp/norepo"

if [ "$failures" -ne 0 ]; then
    echo "docs-only-test: $failures failure(s)"
    exit 1
fi
echo "docs-only-test: ok"
