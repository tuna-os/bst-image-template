#!/usr/bin/env bash
set -euo pipefail

output_dir="${1:?usage: mkosi-ddi-boot-test.sh OUTPUT_DIR [LOG_DIR]}"
log_dir="${2:-$output_dir/boot-test}"
qemu="${QEMU:-qemu-system-x86_64}"
timeout_seconds="${DDI_BOOT_TIMEOUT:-240}"

command -v "$qemu" >/dev/null || {
    echo "mkosi-ddi-boot-test: required command not found: $qemu" >&2
    exit 1
}
command -v timeout >/dev/null || {
    echo "mkosi-ddi-boot-test: required command not found: timeout" >&2
    exit 1
}

mapfile -t images < <(
    find "$output_dir" -maxdepth 1 -type f -name 'my-image*.raw' \
        ! -name '*.esp.raw' ! -name '*.root-*.raw' -print | sort
)
if [ "${#images[@]}" -ne 1 ]; then
    echo "mkosi-ddi-boot-test: expected one full my-image*.raw disk image in $output_dir; found ${#images[@]}" >&2
    exit 1
fi

if [ -n "${OVMF_CODE:-}" ] && [ -n "${OVMF_VARS:-}" ]; then
    code="$OVMF_CODE"
    vars_template="$OVMF_VARS"
elif [ -f /usr/share/OVMF/OVMF_CODE_4M.fd ] && [ -f /usr/share/OVMF/OVMF_VARS_4M.fd ]; then
    code=/usr/share/OVMF/OVMF_CODE_4M.fd
    vars_template=/usr/share/OVMF/OVMF_VARS_4M.fd
elif [ -f /usr/share/OVMF/OVMF_CODE.fd ] && [ -f /usr/share/OVMF/OVMF_VARS.fd ]; then
    code=/usr/share/OVMF/OVMF_CODE.fd
    vars_template=/usr/share/OVMF/OVMF_VARS.fd
else
    echo "mkosi-ddi-boot-test: no OVMF firmware found; install ovmf" >&2
    exit 1
fi
for firmware in "$code" "$vars_template"; do
    [ -f "$firmware" ] || {
        echo "mkosi-ddi-boot-test: firmware file not found: $firmware" >&2
        exit 1
    }
done

mkdir -p "$log_dir"
serial_log="$log_dir/serial.log"
qemu_log="$log_dir/qemu.log"
vars="$log_dir/OVMF_VARS.fd"
cp "$vars_template" "$vars"

machine=q35
cpu=max
if [ -w /dev/kvm ]; then
    machine=q35,accel=kvm
    cpu=host
fi

set +e
timeout --foreground --signal=TERM --kill-after=10s "${timeout_seconds}s" \
    "$qemu" \
    -machine "$machine" -cpu "$cpu" -smp 2 -m 4096 \
    -drive "if=pflash,format=raw,unit=0,readonly=on,file=$code" \
    -drive "if=pflash,format=raw,unit=1,file=$vars" \
    -drive "if=none,id=ddi,format=raw,snapshot=on,file=${images[0]}" \
    -device virtio-blk-pci,drive=ddi,bootindex=1 \
    -nic none -display none -serial "file:$serial_log" -monitor none -no-reboot \
    >"$qemu_log" 2>&1
qemu_status=$?
set -e

if grep -Eiq 'login:[[:space:]]*$' "$serial_log"; then
    echo "mkosi-ddi-boot-test: reached the serial login prompt"
    exit 0
fi

echo "mkosi-ddi-boot-test: did not reach a serial login prompt (qemu/timeout status $qemu_status)" >&2
for log in "$serial_log" "$qemu_log"; do
    if [ -s "$log" ]; then
        echo "--- $log (last 80 lines) ---" >&2
        tail -n 80 "$log" >&2
    fi
done
exit 1
