#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
sysupdate="${SYSTEMD_SYSUPDATE:-systemd-sysupdate}"
command -v "$sysupdate" >/dev/null || {
    echo "mkosi-ddi-update-dry-run: required command not found: $sysupdate" >&2
    exit 1
}

tmp="$(mktemp -d)"
server_pid=""
cleanup() {
    if [ -n "$server_pid" ]; then
        kill "$server_pid" 2>/dev/null || true
        wait "$server_pid" 2>/dev/null || true
    fi
    rm -rf "$tmp"
}
trap cleanup EXIT

definitions="$tmp/definitions"
source_root="$tmp/source"
source_dir="$source_root/my-image"
target_root="$tmp/target"
mkdir -p "$definitions" "$source_dir" \
    "$target_root/sysupdate/root" \
    "$target_root/sysupdate/verity" \
    "$target_root/sysupdate/uki" \
    "$target_root/etc"
cat > "$target_root/etc/os-release" <<'EOF'
ID=ddi-update-test
VERSION_ID=1
IMAGE_ID=my-image
IMAGE_VERSION=1
EOF

for spec in "10-root:root" "20-verity:verity" "30-uki:uki"; do
    name="${spec%%:*}"
    target="${spec#*:}"
    awk -v target="$target" '
        /^\[Source\]/ { section = "source" }
        /^\[Target\]/ { section = "target" }
        section == "target" && /^Type=/ { print "Type=regular-file"; next }
        section == "target" && /^Path=/ { print "Path=sysupdate/" target; next }
        section == "target" && /^PathRelativeTo=/ { next }
        section == "target" && /^MatchPartitionType=/ { next }
        { print }
    ' "$root/examples/mkosi-ddi/sysupdate.d/$name.transfer" \
        > "$definitions/$name.transfer"
done

cat > "$tmp/http-server.py" <<'PY'
import http.server
import sys

directory, port_file = sys.argv[1:]

class QuietHandler(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=directory, **kwargs)

    def log_message(self, _format, *_args):
        pass

server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), QuietHandler)
with open(port_file, "w", encoding="ascii") as output:
    output.write(str(server.server_address[1]))
server.serve_forever()
PY
port_file="$tmp/http-port"
python3 "$tmp/http-server.py" "$source_root" "$port_file" &
server_pid=$!
for _ in {1..50}; do
    [ -s "$port_file" ] && break
    sleep 0.1
done
[ -s "$port_file" ] || {
    echo "mkosi-ddi-update-dry-run: local HTTP server did not start" >&2
    exit 1
}
source_url="http://127.0.0.1:$(cat "$port_file")/my-image/"

for spec in "10-root:root-x86-64.raw" "20-verity:root-x86-64-verity.raw" "30-uki:efi"; do
    name="${spec%%:*}"
    suffix="${spec#*:}"
    sed -i "s|^Path=https://updates.example.invalid/my-image/$|Path=$source_url|" \
        "$definitions/$name.transfer"
    test -s "$definitions/$name.transfer" || {
        echo "mkosi-ddi-update-dry-run: failed to create $name transfer definition" >&2
        exit 1
    }
    printf 'synthetic v2 %s\n' "$suffix" > "$source_dir/my-image_2.$suffix"
done

printf 'synthetic v1 root\n' > "$target_root/sysupdate/root/my-image_1-root"
printf 'synthetic v1 verity\n' > "$target_root/sysupdate/verity/my-image_1-verity"
printf 'synthetic v1 UKI\n' > "$target_root/sysupdate/uki/my-image_1.efi"
(cd "$source_dir" && sha256sum my-image_2.root-x86-64.raw my-image_2.root-x86-64-verity.raw my-image_2.efi > SHA256SUMS)

before="$(find "$target_root/sysupdate" -type f -print0 | sort -z | xargs -0 sha256sum)"
candidate="$("$sysupdate" \
    --root="$target_root" \
    --definitions="$definitions" \
    --no-pager \
    check-new)"
after="$(find "$target_root/sysupdate" -type f -print0 | sort -z | xargs -0 sha256sum)"

[ "$candidate" = 2 ] || {
    echo "mkosi-ddi-update-dry-run: expected complete v2 candidate, got '$candidate'" >&2
    exit 1
}
[ "$before" = "$after" ] || {
    echo "mkosi-ddi-update-dry-run: check-new modified the installed v1 fixture" >&2
    exit 1
}
[ ! -e "$target_root/sysupdate/root/my-image_2-root" ] \
    || { echo "mkosi-ddi-update-dry-run: check-new installed v2 unexpectedly" >&2; exit 1; }

echo "mkosi-ddi-update-dry-run: sysupdate selected complete v2 without modifying v1"
