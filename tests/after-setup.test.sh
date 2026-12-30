#!/usr/bin/env bash
# The script tests that depend on the repository's names still pass in a copy
# that scripts/setup.sh has set up. Do not add this file to its own list.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT

(cd "$root" && git ls-files -z | xargs -0 -I{} cp --parents {} "$tmp")
git -C "$tmp" init -q
git -C "$tmp" add -A
(cd "$tmp" && scripts/setup.sh acme my-os >/dev/null)
git -C "$tmp" add -A
git -C "$tmp" -c user.name=test -c user.email=test@example.invalid \
    -c commit.gpgsign=false commit -qm setup

for t in setup iso-tools-cached mkosi-ddi mkosi-ddi-boot-test; do
    bash "$tmp/tests/$t.test.sh" || { echo "FAIL: $t.test.sh after setup" >&2; exit 1; }
done
echo ok
