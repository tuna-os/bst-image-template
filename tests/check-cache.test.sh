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
