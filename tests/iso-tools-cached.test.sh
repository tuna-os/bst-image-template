#!/usr/bin/env bash
# `just iso` stops before any build when the caches do not have the ISO tools.
set -euo pipefail

repo=$(cd "$(dirname "$0")/.." && pwd)
real_just=$(command -v just)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# A copy, because the recipe deletes .build-iso next to the Justfile.
mkdir -p "$tmp/bin" "$tmp/project/elements/custom"
cp "$repo/Justfile" "$repo/iso.justfile" "$tmp/project/"
cp "$repo/elements/custom/os-release.bst" "$tmp/project/elements/custom/"

cat > "$tmp/bin/just" <<'EOS'
#!/usr/bin/env bash
set -euo pipefail
echo "$*" >> "$CALLS"
case "$*" in
    "bst artifact pull "*) exit "${PULL_STATUS:-0}" ;;
    "bst artifact show "*) cat "$SHOW_FIXTURE"; exit "${SHOW_STATUS:-0}" ;;
    "bst shell "*)
        touch .build-iso/out/dakota-live.iso
        echo '{}' > .build-iso/out/dakota-live.json ;;
esac
EOS
cat > "$tmp/bin/skopeo" <<'EOS'
#!/usr/bin/env bash
echo "skopeo $*" >> "$CALLS"
EOS
chmod +x "$tmp/bin/just" "$tmp/bin/skopeo"

run_iso() {
    : > "$tmp/calls"
    BUILD_IMAGE_NAME=my-image CALLS="$tmp/calls" PULL_STATUS="${PULL_STATUS:-0}" SHOW_FIXTURE="$1" SHOW_STATUS="${2:-0}" PATH="$tmp/bin:$PATH" \
        "$real_just" --justfile "$tmp/project/Justfile" iso > "$tmp/output" 2>&1
}

fail() { echo "FAIL: $1" >&2; cat "$tmp/output" "$tmp/calls" >&2; exit 1; }

expect_stop() {
    if run_iso "$@"; then fail "just iso succeeded without cached tools ($1)"; fi
    grep -qF "ERROR: cannot download dakota.bst:iso/tools.bst" "$tmp/output" \
        || fail "no clear message ($1)"
    if grep -qE '^(bst (build|shell)|skopeo) ' "$tmp/calls"; then fail "went on after the check ($1)"; fi
}

cat > "$tmp/cached" <<'EOS'
      cached dakota.bst:freedesktop-sdk.bst:components/python3.bst
      cached dakota.bst:iso/tools.bst

EOS
# A cache lists this artifact but has lost its files: pull skips it.
cat > "$tmp/unpullable" <<'EOS'
      cached dakota.bst:freedesktop-sdk.bst:components/python3.bst
   available dakota.bst:iso/tools.bst
EOS
cat > "$tmp/missing" <<'EOS'
      cached dakota.bst:freedesktop-sdk.bst:components/python3.bst
  not cached dakota.bst:iso/tools.bst
EOS
: > "$tmp/empty"

expect_stop "$tmp/missing"
grep -qF "not cached dakota.bst:iso/tools.bst" "$tmp/output" || fail "missing element not listed"
expect_stop "$tmp/unpullable"
grep -qF "available dakota.bst:iso/tools.bst" "$tmp/output" || fail "unpullable element not listed"
expect_stop "$tmp/empty"
expect_stop "$tmp/cached" 1
PULL_STATUS=1 expect_stop "$tmp/cached"

run_iso "$tmp/cached" || fail "just iso failed with cached tools"
grep -qF "bst artifact pull --deps run dakota.bst:iso/tools.bst" "$tmp/calls" || fail "tools not fetched"
grep -qF "bst artifact show --deps run dakota.bst:iso/tools.bst" "$tmp/calls" || fail "no cache check"
if grep -q '^bst build ' "$tmp/calls"; then fail "a build can compile from source"; fi
test -f "$tmp/project/.build-iso/my-image-live.iso" || fail "no ISO"
echo PASS
