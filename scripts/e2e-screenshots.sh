#!/usr/bin/env bash
# Boot a disk image or ISO in QEMU and save screenshots of the screen.
#
#   scripts/e2e-screenshots.sh IMAGE OUTDIR [COUNT] [INTERVAL_SECONDS]
#
# It takes COUNT screenshots (default 6), INTERVAL_SECONDS apart (default
# 20), as OUTDIR/step-01.png and so on, then stops the VM. It exits non-zero
# when the VM stops before the last screenshot or a screenshot is missing,
# so a CI job fails when the image does not boot.
#
# Environment: QEMU (default qemu-system-x86_64), QEMU_MEMORY (default 4G),
# QEMU_ARGS (extra arguments, e.g. "-enable-kvm -cpu host" or an OVMF
# -drive for UEFI), BOOT_WAIT (seconds before the first screenshot, default
# 30).
set -euo pipefail

image="${1:?usage: e2e-screenshots.sh IMAGE OUTDIR [COUNT] [INTERVAL]}"
out="${2:?usage: e2e-screenshots.sh IMAGE OUTDIR [COUNT] [INTERVAL]}"
count="${3:-6}"
interval="${4:-20}"
qemu="${QEMU:-qemu-system-x86_64}"

[ -f "$image" ] || { echo "ERROR: no such image: $image" >&2; exit 1; }
mkdir -p "$out"
out="$(cd "$out" && pwd)"

case "$image" in
    *.iso) media=(-cdrom "$image" -boot d) ;;
    *) media=(-drive "file=$image,format=raw,if=virtio,snapshot=on") ;;
esac

# The monitor reads from a FIFO: "screendump FILE" saves the screen as PPM.
fifo="$(mktemp -u)"
mkfifo "$fifo"
exec 3<>"$fifo"
# shellcheck disable=SC2086
"$qemu" -m "${QEMU_MEMORY:-4G}" -display none -vga virtio \
    -serial "file:$out/serial.log" -monitor stdio "${media[@]}" ${QEMU_ARGS:-} \
    <&3 >/dev/null 2>"$out/qemu.log" &
pid=$!
# shellcheck disable=SC2317,SC2329
cleanup() {
    echo quit >&3 2>/dev/null || true
    kill "$pid" 2>/dev/null || true
    exec 3>&-
    rm -f "$fifo"
}
trap cleanup EXIT

sleep "${BOOT_WAIT:-30}"
for i in $(seq 1 "$count"); do
    kill -0 "$pid" 2>/dev/null || { echo "ERROR: the VM stopped before screenshot $i" >&2; exit 1; }
    n="$(printf '%02d' "$i")"
    echo "screendump $out/step-$n.ppm" >&3
    for _ in $(seq 1 50); do [ -s "$out/step-$n.ppm" ] && break; sleep 0.2; done
    [ -s "$out/step-$n.ppm" ] || { echo "ERROR: no screenshot $n" >&2; exit 1; }
    sleep 0.5
    if command -v magick >/dev/null; then magick "$out/step-$n.ppm" "$out/step-$n.png"
    else convert "$out/step-$n.ppm" "$out/step-$n.png"; fi
    rm -f "$out/step-$n.ppm"
    echo "==> step-$n.png"
    [ "$i" -lt "$count" ] && sleep "$interval"
done
exit 0
