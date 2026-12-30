#!/usr/bin/env bash
# Run the real systemd-repart, offline and unprivileged, on the DDI definitions.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }
# mkfs tools live in sbin, which an unprivileged PATH may lack.
PATH="$PATH:/usr/sbin:/sbin"
for command in systemd-repart mkfs.ext4 mkfs.vfat mcopy debugfs jq; do
    command -v "$command" >/dev/null || fail "required command not found: $command"
done

mkdir -p "$tmp/tree/usr" "$tmp/tree/boot" "$tmp/tree/efi" "$tmp/out"
echo root-marker > "$tmp/tree/usr/marker"
echo boot-marker > "$tmp/tree/boot/boot-marker"
echo efi-marker > "$tmp/tree/efi/efi-marker"

systemd-repart --empty=create --size=auto --dry-run=no --offline=yes --split=yes \
    --json=short --root="$tmp/tree" \
    --definitions="$root/examples/mkosi-ddi/mkosi.repart" \
    "$tmp/out/my-image_1.raw" > "$tmp/repart.json" \
    || fail "systemd-repart rejected the definitions"

# Print the split file of the one partition whose type matches the regex.
split_file() {
    jq -er --arg type "$1" \
        '[.[] | select(.type | test($type))] | if length == 1 then .[0].split_path else empty end' \
        "$tmp/repart.json" || fail "expected one partition of type $1"
}
esp="$(split_file '^esp$')"
data="$(split_file '^root(-(x86-64|arm64))?$')"
verity="$(split_file '^root(-(x86-64|arm64))?-verity$')"

[[ "$(debugfs -R 'cat /usr/marker' "$data" 2>/dev/null)" == root-marker ]] \
    || fail "the root partition does not contain the tree"
for marker in boot-marker efi-marker; do
    [[ "$(mcopy -i "$esp" "::/$marker" - 2>/dev/null)" == "$marker" ]] \
        || fail "the ESP does not contain $marker"
done
[ -s "$verity" ] || fail "the verity partition is empty"
jq -e 'any(.[]; .roothash // "" | test("^[0-9a-f]{64}$"))' "$tmp/repart.json" >/dev/null \
    || fail "systemd-repart reported no roothash"

echo ok
