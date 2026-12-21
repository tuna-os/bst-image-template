#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }
has() { grep -qF -- "$2" "$tmp/r/$1" || fail "$1 lacks: $2"; }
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
run_pin() { (cd "$tmp/r" && scripts/pin-junction.sh "$@"); }

real_git=$(command -v git)
mkdir "$tmp/bin"
cat >"$tmp/bin/git" <<'EOF'
#!/usr/bin/env bash
if [ "$1" = ls-remote ]; then
  case "$*" in
    *refs/heads/missing*) exit 0 ;;
    *) printf '%s\trefs/heads/testing\n' "$PIN_SHA" ;;
  esac
else
  exec "$REAL_GIT" "$@"
fi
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
export REAL_GIT="$real_git" PIN_SHA=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
export DIGEST=dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd
export CALL_LOG="$tmp"
export PATH="$tmp/bin:$PATH"

fresh
cat >"$tmp/r/elements/with-ref.bst" <<'EOF'
kind: junction
sources:
- kind: tar
  url: https://github.com/acme/project/archive/old.tar.gz
  ref: old-digest
EOF
cat >"$tmp/r/elements/without-ref.bst" <<'EOF'
kind: junction
sources:
- kind: tar
  url: https://github.com/acme/project/archive/old.tar.gz
EOF

(cd "$tmp/r" && scripts/pin-junction.sh elements/with-ref.bst testing >/dev/null)
has elements/with-ref.bst "  url: https://github.com/acme/project/archive/$PIN_SHA.tar.gz"
has elements/with-ref.bst "  ref: $DIGEST"
! grep -qF old-digest "$tmp/r/elements/with-ref.bst" || fail "old ref remains"

(cd "$tmp/r" && scripts/pin-junction.sh elements/without-ref.bst testing >/dev/null)
has elements/without-ref.bst "  url: https://github.com/acme/project/archive/$PIN_SHA.tar.gz"
has elements/without-ref.bst "  ref: $DIGEST"
[ "$(grep -n '  url:' "$tmp/r/elements/without-ref.bst" | cut -d: -f1)" -eq 4 ] ||
  fail "rewritten url is not on the expected line"
[ "$(grep -n '  ref:' "$tmp/r/elements/without-ref.bst" | cut -d: -f1)" -eq 5 ] ||
  fail "inserted ref does not immediately follow url"

cat >"$tmp/r/elements/non-github.bst" <<'EOF'
sources:
- kind: tar
  url: https://example.com/archive/source.tar.gz
EOF
expect_exit 1 run_pin elements/non-github.bst
expect_exit 2 run_pin elements/dakota.bst
expect_exit 1 run_pin elements/with-ref.bst missing

echo ok
