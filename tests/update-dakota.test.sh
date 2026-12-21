#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }
expect_exit() {
  expected=$1
  shift
  set +e
  "$@" >/dev/null 2>&1
  actual=$?
  set -e
  [ "$actual" -eq "$expected" ] || fail "expected exit $expected, got $actual"
}
fresh() {
  rm -rf "$tmp/r"
  mkdir "$tmp/r"
  (cd "$root" && git ls-files -z | xargs -0 -I{} cp --parents {} "$tmp/r")
}
set_dakota() {
  cat >"$tmp/r/elements/dakota.bst" <<EOF
kind: tar
sources:
- kind: tar
  url: https://github.com/projectbluefin/dakota/archive/$1.tar.gz
  ref: old-digest
EOF
}
run_update() { (cd "$tmp/r" && scripts/update-dakota.sh); }
has() { grep -qF -- "$1" "$tmp/r/elements/dakota.bst" || fail "dakota.bst lacks: $1"; }

real_git=$(command -v git)
mkdir "$tmp/bin"
cat >"$tmp/bin/git" <<'EOF'
#!/usr/bin/env bash
exec "$REAL_GIT" "$@"
EOF
cat >"$tmp/bin/gh" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "${GH_SHA:-}"
EOF
cat >"$tmp/bin/curl" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$CALL_LOG/curl"
printf 'archive contents\n'
EOF
cat >"$tmp/bin/sha256sum" <<'EOF'
#!/usr/bin/env bash
cat >/dev/null
printf '%s  -\n' "$DIGEST"
EOF
chmod +x "$tmp/bin/"*
export REAL_GIT="$real_git"
export LATEST=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
export OLD=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
export DIGEST=dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd
export CALL_LOG="$tmp" PATH="$tmp/bin:$PATH"

fresh
set_dakota "$LATEST"
cp "$tmp/r/elements/dakota.bst" "$tmp/before"
export GH_SHA="$LATEST"
run_update >/dev/null
cmp -s "$tmp/before" "$tmp/r/elements/dakota.bst" || fail "already-current pin changed"
[ ! -s "$tmp/curl" ] || fail "curl ran for an already-current pin"

set_dakota "$OLD"
run_update >/dev/null
has "url: https://github.com/projectbluefin/dakota/archive/$LATEST.tar.gz"
has "ref: $DIGEST"
grep -qF "https://github.com/projectbluefin/dakota/archive/$LATEST.tar.gz" "$tmp/curl" ||
  fail "curl was not called for the updated archive"

set_dakota "$OLD"
cp "$tmp/r/elements/dakota.bst" "$tmp/before"
export GH_SHA=
expect_exit 1 run_update
cmp -s "$tmp/before" "$tmp/r/elements/dakota.bst" || fail "no-run failure changed dakota.bst"

echo ok
