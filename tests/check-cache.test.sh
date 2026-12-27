#!/usr/bin/env bash
set -euo pipefail

repo=$(cd "$(dirname "$0")/.." && pwd)
real_just=$(command -v just)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

mkdir -p "$tmp/bin"
cat > "$tmp/bin/just" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
cat "$CHECK_CACHE_FIXTURE"
EOF
chmod +x "$tmp/bin/just"

run_check_cache() {
    local fixture=$1
    local expected=$2
    local output

    output=$(cd "$tmp" && CHECK_CACHE_FIXTURE="$fixture" PATH="$tmp/bin:$PATH" \
        "$real_just" --justfile "$repo/Justfile" check-cache)
    test ! -e "$repo/.bst-artifact-show.txt"
    grep -F "$expected" <<<"$output"
}

cat > "$tmp/all-cached.txt" <<'EOF'
cached a1b2c3d4 oci/cached.bst
EOF
cat > "$tmp/mixed.txt" <<'EOF'
cached a1b2c3d4 oci/cached.bst
not cached oci/uncached.bst
EOF

run_check_cache "$tmp/all-cached.txt" "Elements by state:"
run_check_cache "$tmp/mixed.txt" "  oci/uncached.bst"

# A failing bst command must fail the recipe and show why, not print an empty list.
cat > "$tmp/bin/just" <<'EOF2'
#!/usr/bin/env bash
echo "partial stdout from bst"
echo "podman: cannot connect" >&2
exit 125
EOF2

status=0
output=$(cd "$tmp" && PATH="$tmp/bin:$PATH" \
    "$real_just" --justfile "$repo/Justfile" check-cache 2>&1) || status=$?
if [ "$status" -eq 0 ]; then
    echo "FAIL: check-cache exited 0 when bst failed:" >&2
    echo "$output" >&2
    exit 1
fi
if grep -Fq "Elements by state:" <<<"$output"; then
    echo "FAIL: check-cache printed summary when bst failed:" >&2
    echo "$output" >&2
    exit 1
fi
grep -F "podman: cannot connect" <<<"$output"
grep -F "partial stdout from bst" <<<"$output"
test ! -e "$repo/.bst-artifact-show.txt"
test ! -e "$repo/.bst-artifact-show.err"

# Log-only output leaves no element lines for grep -v, which must still succeed.
cat > "$tmp/bin/just" <<'EOF3'
#!/usr/bin/env bash
echo "[00:00:00] STATUS  Fetching ..."
EOF3

output=$(cd "$tmp" && PATH="$tmp/bin:$PATH" \
    "$real_just" --justfile "$repo/Justfile" check-cache)
grep -F "Elements by state:" <<<"$output"
grep -F "To build:" <<<"$output"
test ! -e "$repo/.bst-artifact-show.txt"
test ! -e "$repo/.bst-artifact-show.err"
