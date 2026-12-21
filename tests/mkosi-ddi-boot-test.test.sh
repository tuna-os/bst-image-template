#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

mkdir -p "$tmp/output" "$tmp/bin"
touch "$tmp/output/my-image_1.raw" "$tmp/output/my-image_1.root.raw"
touch "$tmp/OVMF_CODE.fd" "$tmp/OVMF_VARS.fd"
cat > "$tmp/bin/qemu-system-x86_64" <<'EOF'
#!/usr/bin/env bash
while [ "$#" -gt 0 ]; do
    if [ "$1" = -serial ]; then
        if [ -z "${MOCK_NO_LOGIN:-}" ]; then
            printf 'my-image login: ' > "${2#file:}"
        else
            : > "${2#file:}"
        fi
        exit 0
    fi
    shift
done
exit 2
EOF
chmod +x "$tmp/bin/qemu-system-x86_64"

PATH="$tmp/bin:$PATH" \
OVMF_CODE="$tmp/OVMF_CODE.fd" \
OVMF_VARS="$tmp/OVMF_VARS.fd" \
    bash "$root/scripts/mkosi-ddi-boot-test.sh" "$tmp/output" "$tmp/logs"

if MOCK_NO_LOGIN=1 PATH="$tmp/bin:$PATH" \
    OVMF_CODE="$tmp/OVMF_CODE.fd" \
    OVMF_VARS="$tmp/OVMF_VARS.fd" \
    bash "$root/scripts/mkosi-ddi-boot-test.sh" "$tmp/output" "$tmp/failure-logs" >/dev/null 2>&1; then
    echo "expected the boot test to reject missing serial-login output" >&2
    exit 1
fi

echo ok
