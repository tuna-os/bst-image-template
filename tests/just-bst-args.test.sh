#!/usr/bin/env bash
# Tests that `just bst` passes its arguments to bst unsplit and unexpanded,
# with a stubbed podman.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }

mkdir -p "$tmp/bin" "$tmp/home" "$tmp/work"
# Glob bait: '*.bst' must reach bst as is, not as this file name.
touch "$tmp/work/glob-match.bst"

cat >"$tmp/bin/podman" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@" >"$PODMAN_ARGS"
EOF
chmod +x "$tmp/bin/podman"
export PODMAN_ARGS="$tmp/args"

run_bst() {
    (cd "$tmp/work" && HOME="$tmp/home" PATH="$tmp/bin:$PATH" \
        just --justfile "$root/Justfile" --working-directory "$tmp/work" bst "$@") >/dev/null
}

# The arguments that podman passes to bst: everything after the $0 word "bst".
bst_args() { sed -n '/^bst$/,$p' "$PODMAN_ARGS" | tail -n +2; }

check() {
    local message="$1"
    bst_args >"$tmp/actual"
    if ! cmp -s "$tmp/expected" "$tmp/actual"; then
        diff "$tmp/expected" "$tmp/actual" >&2 || true
        fail "$message"
    fi
}

run_bst show --format '%{name} %{state}' 'spaced element.bst'
printf '%s\n' --no-interactive show --format '%{name} %{state}' 'spaced element.bst' >"$tmp/expected"
check "arguments with spaces were split"

run_bst show '*.bst' 'a?b' '[x]'
printf '%s\n' --no-interactive show '*.bst' 'a?b' '[x]' >"$tmp/expected"
check "arguments with glob characters were expanded"

BST_FLAGS='--config /src/buildstream-ci.conf' run_bst build oci/image.bst
printf '%s\n' --config /src/buildstream-ci.conf build oci/image.bst >"$tmp/expected"
check "BST_FLAGS were not split into words"

echo "ok"
