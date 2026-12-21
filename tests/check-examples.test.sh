#!/usr/bin/env bash
# Tests check-examples argument handling without BuildStream or podman.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }

repo="$tmp/repo"
mkdir -p "$repo/scripts" "$repo/examples/desktops/demo/elements" "$tmp/bin"
script="${CHECK_EXAMPLES_SCRIPT:-$root/scripts/check-examples.sh}"
cp "$script" "$repo/scripts/check-examples.sh"
chmod +x "$repo/scripts/check-examples.sh"
touch "$repo/project.conf"

cat >"$repo/examples/desktops/demo/elements/spaced element.bst" <<'EOF'
kind: manual
EOF
cat >"$repo/examples/desktops/demo/elements/junction.bst" <<'EOF'
kind: junction
sources:
- kind: tar
  url: https://example.com/archive/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.tar.gz
EOF

cat >"$tmp/bin/just" <<'EOF'
#!/usr/bin/env bash
printf x >>"$JUST_CALLS"
printf '%s\n' "$@" >>"$JUST_ARGS"
EOF
chmod +x "$tmp/bin/just"
export JUST_CALLS="$tmp/calls" JUST_ARGS="$tmp/args"
git -C "$repo" init -q
git -C "$repo" add -A

PATH="$tmp/bin:$PATH" "$repo/scripts/check-examples.sh" demo >/dev/null
[ "$(wc -c <"$JUST_CALLS")" -eq 1 ] || fail "expected one just invocation"
printf '%s\n' bst show --deps all --format '%{name}' 'spaced element.bst' >"$tmp/expected"
cmp -s "$tmp/expected" "$JUST_ARGS" || fail "just received unexpected arguments"

set +e
output=$("$repo/scripts/check-examples.sh" nonexistent 2>&1)
status=$?
set -e
[ "$status" -eq 2 ] || fail "invalid example exited $status, expected 2"
[[ "$output" == *"check-examples: no example 'nonexistent'"* ]] ||
  fail "invalid example message missing"

echo ok
