#!/usr/bin/env bash
# The live ISO stays in Actions artifacts: no workflow pushes it to a registry
# or a release, and nothing refers to a live-iso package.
set -euo pipefail
cd "$(dirname "$0")/.."

fail=0
if grep -nE 'oras (push|cp)|gh release|/live-iso' .github/workflows/*.yml; then
    echo "FAIL: a workflow publishes or downloads a published ISO" >&2
    fail=1
fi
if grep -n 'packages: write' .github/workflows/build-iso.yml .github/workflows/e2e.yml; then
    echo "FAIL: an ISO workflow can write packages" >&2
    fail=1
fi
if grep -rnE 'live-iso:|/live-iso\b' README.md docs --include='*.md' | grep -v 'projectbluefin/dakota'; then
    echo "FAIL: the documentation offers a published ISO" >&2
    fail=1
fi
[ "$fail" -eq 0 ] && echo "ok: the live ISO is not published"
exit "$fail"
