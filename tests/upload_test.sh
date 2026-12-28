#!/bin/bash
# Tests for the checks scripts/upload.sh makes before contacting Proton.
# Every case here exits before credentials are loaded, so nothing is sent.

set -uo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

UPLOAD="scripts/upload.sh"
FAIL_FAST=0
[[ "${1:-}" == "--fail-fast" ]] && FAIL_FAST=1

pass=0; fail=0

ok()   { printf "PASS  %s\n" "$1"; pass=$((pass + 1)); }
fail() { printf "FAIL  %s\n" "$1"; fail=$((fail + 1)); (( FAIL_FAST )) && exit 1 || true; }

private_tmp=$(mktemp -d)
trap 'rm -rf "$private_tmp"' EXIT

run_upload() {
    PRIVATE_DIR="$private_tmp" bash "$UPLOAD" --dry-run < /dev/null 2>&1
}

expect_refusal() {
    local description="$1" expected="$2" output status
    output=$(run_upload)
    status=$?
    [[ $status -ne 0 && "$output" == *"$expected"* ]] \
        && ok "$description" \
        || fail "$description (status $status: $output)"
}

# 1. A missing alias domains list is refused
expect_refusal "refuses a missing alias-domains.txt" "missing or empty"

# 2. A blank alias domains list is refused
printf "\n  \n" > "$private_tmp/alias-domains.txt"
expect_refusal "refuses a blank alias-domains.txt" "missing or empty"

# 3. The example alias domains list is refused
cp private-examples/alias-domains.txt "$private_tmp/alias-domains.txt"
expect_refusal "refuses the example alias-domains.txt" "still the example"

# ── summary ───────────────────────────────────────────────────────────────────
printf "\n%d passed, %d failed\n" "$pass" "$fail"
(( fail == 0 ))
