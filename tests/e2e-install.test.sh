#!/usr/bin/env bash
# Tests scripts/e2e-install.py with a fake QEMU (no VM needed).
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

: > "$tmp/test.iso"
: > "$tmp/code.fd"
: > "$tmp/vars.fd"

cat > "$tmp/qemu-fake" <<'Q'
#!/usr/bin/env bash
set -euo pipefail
serial=""
is_install=0
has_snapshot=0
while [ "$#" -gt 0 ]; do
  case "$1" in
    -serial)
      serial="${2#file:}"
      shift 2
      ;;
    -device)
      case "$2" in
        *bootindex=2*) is_install=1 ;;
      esac
      shift 2
      ;;
    -drive)
      case "$2" in
        *snapshot=on*) has_snapshot=1 ;;
      esac
      shift 2
      ;;
    *)
      shift
      ;;
  esac
done

write_ppm() {
  printf 'P6\n1 1\n255\n\377\0\0' > "$1"
}

if [ "$is_install" -eq 1 ]; then
  case "${FAKE_MODE:-ok}" in
    install-dead)
      exit 1
      ;;
    install-emergency)
      printf 'e2e-install: emergency mode\n' >> "$serial"
      while read -r cmd arg; do
        [ "$cmd" = "quit" ] && exit 0
      done
      exit 0
      ;;
    missing-stage)
      printf 'e2e-install: STAGE live-welcome\n' >> "$serial"
      read -r cmd arg && [ "$cmd" = "screendump" ] && write_ppm "$arg"
      printf 'e2e-install: PASS\ne2e-install: end\n' >> "$serial"
      exit 0
      ;;
    noisy)
      # console noise glued to the first marker, and a marker written in two parts
      printf '[  OK  ] Started foo.e2e-install: STAGE live-welcome\n' >> "$serial"
      read -r cmd arg && [ "$cmd" = "screendump" ] && write_ppm "$arg"
      printf 'e2e-install: STAGE account-' >> "$serial"
      sleep 1
      printf 'setup\n' >> "$serial"
      read -r cmd arg && [ "$cmd" = "screendump" ] && write_ppm "$arg"
      printf 'e2e-install: STAGE install-finished\n' >> "$serial"
      read -r cmd arg && [ "$cmd" = "screendump" ] && write_ppm "$arg"
      printf 'e2e-install: PASS\ne2e-install: end\n' >> "$serial"
      exit 0
      ;;
  esac
  for stage in live-welcome account-setup install-finished; do
    printf 'e2e-install: STAGE %s\n' "$stage" >> "$serial"
    if read -r cmd arg && [ "$cmd" = "screendump" ]; then
      write_ppm "$arg"
    fi
  done
  printf 'e2e-install: PASS\ne2e-install: end\n' >> "$serial"
  exit 0
fi

if [ "$has_snapshot" -ne 1 ]; then
  echo "expected snapshot=on for disk boot" >&2
  exit 2
fi

case "${FAKE_MODE:-ok}" in
  boot-emergency)
    printf 'e2e-boot: emergency mode\n' >> "$serial"
    while read -r cmd arg; do
      [ "$cmd" = "quit" ] && exit 0
    done
    exit 0
    ;;
esac

printf 'e2e-boot: failed units\n' >> "$serial"
if [ "${FAKE_MODE:-ok}" = boot-failed-units ]; then
  printf 'foo.service loaded failed failed Foo\nbar.service loaded failed failed Bar\n' >> "$serial"
fi
printf 'e2e-boot: end\ne2e-boot: PASS\n' >> "$serial"
while read -r cmd arg; do
  case "$cmd" in
    screendump) write_ppm "$arg" ;;
    quit) exit 0 ;;
  esac
done
Q
chmod +x "$tmp/qemu-fake"

run_e2e() {
  local mode="$1" out="$2"
  FAKE_MODE="$mode" \
    QEMU="$tmp/qemu-fake" \
    OVMF_CODE="$tmp/code.fd" \
    OVMF_VARS="$tmp/vars.fd" \
    python3 "$root/scripts/e2e-install.py" "$tmp/test.iso" "$out" --timeout 10 --boot-timeout 10
}

run_e2e ok "$tmp/out-ok"
for shot in step-01-live-welcome.png step-02-account-setup.png step-03-install-finished.png step-04-disk-boot.png; do
  [ -s "$tmp/out-ok/$shot" ] || { echo "FAIL: missing $shot"; exit 1; }
done
[ -f "$tmp/out-ok/install-serial.log" ] || { echo "FAIL: missing install-serial.log"; exit 1; }
[ -f "$tmp/out-ok/disk-serial.log" ] || { echo "FAIL: missing disk-serial.log"; exit 1; }

run_e2e noisy "$tmp/out-noisy"
for shot in step-01-live-welcome.png step-02-account-setup.png step-03-install-finished.png step-04-disk-boot.png; do
  [ -s "$tmp/out-noisy/$shot" ] || { echo "FAIL: noisy: missing $shot"; exit 1; }
done

# failed units on the installed disk are reported as warnings, not as a failure
run_e2e boot-failed-units "$tmp/out-failed-units" 2> "$tmp/failed-units.err" \
  || { cat "$tmp/failed-units.err"; echo "FAIL: boot-failed-units: run must succeed"; exit 1; }
printf '::warning::installed disk: %s failed during boot\n' foo.service bar.service > "$tmp/warnings.want"
grep '^::warning::' "$tmp/failed-units.err" > "$tmp/warnings.got" || true
diff -u "$tmp/warnings.want" "$tmp/warnings.got" \
  || { echo "FAIL: boot-failed-units: wrong warnings"; exit 1; }

for bad in install-dead install-emergency boot-emergency missing-stage; do
  if run_e2e "$bad" "$tmp/out-$bad" 2>/dev/null; then
    echo "FAIL: mode $bad must fail"; exit 1
  fi
done

echo ok
