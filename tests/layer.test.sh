#!/usr/bin/env bash
# `just layer` builds and checks out every element listed in layer.bst.
set -euo pipefail

repo=$(cd "$(dirname "$0")/.." && pwd)
real_just=$(command -v just)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

mkdir -p "$tmp/bin" "$tmp/project/elements/layered"
cp "$repo/Justfile" "$repo/iso.justfile" "$tmp/project/"
cat > "$tmp/bin/just" <<'FAKE'
#!/usr/bin/env bash
# Records each bst call and creates the directory of a checkout.
set -euo pipefail
echo "$*" >> "$JUST_LOG"
if [ "$1 $2 $3" = "bst artifact checkout" ]; then
    mkdir -p "$PROJECT/${!##/src/}"
fi
FAKE
chmod +x "$tmp/bin/just"

layer_bst="$tmp/project/elements/layered/layer.bst"

run_layer() {
    : > "$tmp/just.log"
    JUST_LOG="$tmp/just.log" PROJECT="$tmp/project" PATH="$tmp/bin:$PATH" \
        "$real_just" --justfile "$tmp/project/Justfile" layer > "$tmp/output" 2>&1
}

fail() {
    echo "FAIL: $1" >&2
    cat "$tmp/output" "$tmp/just.log" >&2
    exit 1
}

# A fixed layer.bst: users edit the one in the repository.
write_layer_bst() {
    cat > "$layer_bst" <<'BST'
---
kind: stack

depends:
  - custom/os-release.bst
  - custom/files.bst
BST
}

# Trailing comments are accepted; commented-out items are ignored.
write_layer_bst
cat >> "$layer_bst" <<'BST'
  - custom/fastfetch.bst  # my tool
  # - custom/ignored.bst
  # - custom/ignored-too.bst  # not yet
BST
run_layer || fail "just layer failed"
grep -qxF "bst build custom/os-release.bst custom/files.bst custom/fastfetch.bst" "$tmp/just.log" ||
    fail "wrong build command"
for e in os-release files fastfetch; do
    grep -qF "bst artifact checkout --deps none custom/$e.bst " "$tmp/just.log" ||
        fail "custom/$e.bst was not checked out"
done
! grep -q ignored "$tmp/just.log" || fail "a commented-out item was used"

# An item that the recipe cannot parse stops it before it builds anything.
for line in '- "custom/quoted.bst"' '- custom/typo.bs' '- custom/no-space.bst# x' '- custom/two.bst extra' \
    '-custom/no-dash-space.bst' '--custom/two-dashes.bst'; do
    write_layer_bst
    echo "  $line" >> "$layer_bst"
    ! run_layer || fail "just layer accepted: $line"
    grep -qxF -- "  $line" "$tmp/output" || fail "the error does not name: $line"
    [ ! -s "$tmp/just.log" ] || fail "bst ran despite: $line"
done

echo "OK: layer"
