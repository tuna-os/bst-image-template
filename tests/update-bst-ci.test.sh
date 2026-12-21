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
fixture() {
  cat >"$tmp/r/Justfile" <<EOF
bst_ci_commit := "$OLD"
first_pin := "$OLD"
second_pin := "$OLD"
EOF
  cat >"$tmp/r/.github/workflows/pin-test.yml" <<EOF
uses: tuna-os/bst-ci/.github/workflows/build.yml@$OLD
uses: tuna-os/bst-ci/.github/workflows/test.yml@$OLD
EOF
}
run_update() { (cd "$tmp/r" && scripts/update-bst-ci.sh); }
unchanged() {
  cmp -s "$tmp/before-Justfile" "$tmp/r/Justfile" || fail "Justfile changed unexpectedly"
  cmp -s "$tmp/before-workflow" "$tmp/r/.github/workflows/pin-test.yml" ||
    fail "workflow changed unexpectedly"
}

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
export CALL_LOG="$tmp" PATH="$tmp/bin:$PATH"

fresh
fixture
cp "$tmp/r/Justfile" "$tmp/before-Justfile"
cp "$tmp/r/.github/workflows/pin-test.yml" "$tmp/before-workflow"
export GH_SHA="$OLD"
run_update >/dev/null
unchanged

export GH_SHA=not-a-sha
expect_exit 1 run_update
unchanged

export GH_SHA="$LATEST"
fixture
run_update >/dev/null
if grep -R -qF "$OLD" "$tmp/r/Justfile" "$tmp/r/.github/workflows"; then
  fail "old bst-ci pin remains"
fi
count=$(grep -RohF "$LATEST" "$tmp/r/Justfile" "$tmp/r/.github/workflows" | wc -l)
[ "$count" -eq 5 ] || fail "expected 5 rewritten pins, found $count"

cat >"$tmp/r/Justfile" <<'EOF'
some_other_variable := "value"
EOF
cp "$tmp/r/.github/workflows/pin-test.yml" "$tmp/before-workflow"
cp "$tmp/r/Justfile" "$tmp/before-Justfile"
expect_exit 1 run_update
unchanged

echo ok
