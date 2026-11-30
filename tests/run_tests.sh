#!/usr/bin/env bash
# Test harness: runs all tests with the fake podman/curl on PATH.
set -u
REPO="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
export REPO
export PATH="$REPO/tests/fakebin:$PATH"

fails=0
for t in "$REPO"/tests/test_*.sh; do
    echo "== $(basename "$t") =="
    if bash "$t"; then
        :
    else
        fails=$((fails + 1))
    fi
done
echo
if [[ "$fails" -eq 0 ]]; then
    echo "ALL TEST SUITES PASSED"
else
    echo "$fails test suite(s) FAILED"
fi
exit "$fails"
