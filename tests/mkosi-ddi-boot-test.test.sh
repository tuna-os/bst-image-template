#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

mkdir -p "$tmp/output" "$tmp/bin"
for suffix in raw esp.raw root-x86-64.raw root-x86-64-verity.raw; do
    touch "$tmp/output/my-image_1.$suffix"
done
touch "$tmp/OVMF_CODE.fd" "$tmp/OVMF_VARS.fd"
cat > "$tmp/bin/qemu-system-x86_64" <<'EOF'
#!/usr/bin/env bash
# Like a booted guest, write to the ddi disk unless its drive has snapshot=on.
while [ "$#" -gt 0 ]; do
    case "$1" in
        -drive)
            case ",$2," in
                *,id=ddi,*)
                    if [[ ",$2," != *,snapshot=on,* ]]; then
                        file="${2##*file=}"
                        echo 'guest write' >> "${file%%,*}"
                    fi
                    ;;
            esac
            ;;
        -serial)
            if [ -z "${MOCK_NO_LOGIN:-}" ]; then
                printf 'my-image login: ' > "${2#file:}"
            else
                : > "${2#file:}"
            fi
            exit 0
            ;;
    esac
    shift
done
exit 2
EOF
chmod +x "$tmp/bin/qemu-system-x86_64"
(cd "$tmp/output" && sha256sum -- *.raw > SHA256SUMS)

PATH="$tmp/bin:$PATH" \
OVMF_CODE="$tmp/OVMF_CODE.fd" \
OVMF_VARS="$tmp/OVMF_VARS.fd" \
    bash "$root/scripts/mkosi-ddi-boot-test.sh" "$tmp/output" "$tmp/logs"

# The built image is uploaded after the boot test, so booting must not change it.
(cd "$tmp/output" && sha256sum --check --quiet SHA256SUMS)

if MOCK_NO_LOGIN=1 PATH="$tmp/bin:$PATH" \
    OVMF_CODE="$tmp/OVMF_CODE.fd" \
    OVMF_VARS="$tmp/OVMF_VARS.fd" \
    bash "$root/scripts/mkosi-ddi-boot-test.sh" "$tmp/output" "$tmp/failure-logs" >/dev/null 2>&1; then
    echo "expected the boot test to reject missing serial-login output" >&2
    exit 1
fi

echo ok
