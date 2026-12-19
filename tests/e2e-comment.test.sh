#!/usr/bin/env bash
# Tests scripts/e2e-comment.sh.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/out" "$tmp/empty"
: > "$tmp/out/step-01.png"; : > "$tmp/out/step-02.png"

md="$("$root/scripts/e2e-comment.sh" "$tmp/out" https://x.test/p/ Boot)"
grep -q '^<!-- e2e-screenshots -->$' <<<"$md" || { echo "FAIL: marker"; exit 1; }
grep -q '^## Boot$' <<<"$md" || { echo "FAIL: title"; exit 1; }
grep -qF '![step-02](https://x.test/p/step-02.png)' <<<"$md" || { echo "FAIL: image"; exit 1; }
if "$root/scripts/e2e-comment.sh" "$tmp/empty" https://x.test 2>/dev/null; then
  echo "FAIL: no screenshots must fail"; exit 1
fi
echo ok
