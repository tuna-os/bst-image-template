#!/usr/bin/env bash
# Tests scripts/e2e-screenshots.sh with a fake QEMU (no VM needed).
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT

# Fake qemu: answers each "screendump FILE" on stdin with a 1x1 PPM.
cat > "$tmp/qemu-ok" <<'Q'
#!/usr/bin/env bash
while read -r cmd arg; do
  case "$cmd" in screendump) printf 'P6\n1 1\n255\n\377\0\0' > "$arg" ;; quit) exit 0 ;; esac
done
Q
printf '#!/usr/bin/env bash\nexit 1\n' > "$tmp/qemu-dead"
chmod +x "$tmp"/qemu-*
: > "$tmp/disk.img"

BOOT_WAIT=0 QEMU="$tmp/qemu-ok" "$root/scripts/e2e-screenshots.sh" "$tmp/disk.img" "$tmp/out" 2 0
if [ ! -s "$tmp/out/step-01.png" ] || [ ! -s "$tmp/out/step-02.png" ]; then
  echo "FAIL: screenshots missing"
  exit 1
fi

if BOOT_WAIT=1 QEMU="$tmp/qemu-dead" "$root/scripts/e2e-screenshots.sh" "$tmp/disk.img" "$tmp/out2" 1 0 2>/dev/null; then
  echo "FAIL: a VM that dies must fail the run"; exit 1
fi
echo ok
