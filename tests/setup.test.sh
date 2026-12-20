#!/usr/bin/env bash
# Tests scripts/setup.sh and scripts/is-set-up.sh in a temporary copy.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }

# Fresh copy of the tracked files, with its own git repo (for git mv/remote).
fresh() {
  rm -rf "$tmp/r"; mkdir "$tmp/r"
  (cd "$root" && git ls-files -z | xargs -0 -I{} cp --parents {} "$tmp/r")
  git -C "$tmp/r" init -q
  git -C "$tmp/r" add -A
}
isset() { (cd "$tmp/r" && env -u GITHUB_REPOSITORY "$@" scripts/is-set-up.sh); }
has() { grep -qF -- "$2" "$tmp/r/$1" || fail "$1 lacks: $2"; }

fresh
[ "$(isset)" = false ] || fail "fresh copy must not be set up"
[ "$(isset GITHUB_REPOSITORY=tuna-os/bst-image-template)" = true ] || fail "template repo"
[ "$(isset GITHUB_REPOSITORY=Tuna-OS/BST-Image-Template)" = true ] || fail "template repo case"
[ "$(isset GITHUB_REPOSITORY=acme/other)" = false ] || fail "other repo before setup"

# Explicit args, with a title.
(cd "$tmp/r" && scripts/setup.sh Acme Cool-Image "Cool OS" >/dev/null)
[ "$(isset GITHUB_REPOSITORY=acme/cool-image)" = true ] || fail "set up after setup"
has project.conf "name: cool-image"
has elements/oci/image-base.bst "  image-owner: acme"
has elements/oci/image-base.bst "  image-repo: cool-image"
has elements/oci/image-base.bst "  image-title: Cool OS"
has elements/oci/image-base.bst "  image-vendor: acme"
has elements/oci/image-base.bst "  image-url: https://github.com/acme/cool-image"
has elements/custom/os-release.bst '  IMAGE_NAME: "cool-image"'
has elements/custom/os-release.bst '  IMAGE_VENDOR: "acme"'
has elements/custom/os-release.bst 'ghcr.io/acme/cool-image'
has elements/custom/os-release.bst '  IMAGE_PRETTY_NAME: "Cool OS"'
has elements/custom/os-release.bst '  ID: "cool-image"'
has elements/custom/os-release.bst '  HOME_URL: "https://github.com/acme/cool-image"'
has elements/custom/os-release.bst '  BUG_SUPPORT_URL: "https://github.com/acme/cool-image/issues"'
has elements/custom/signing.bst "  signed-repo: ghcr.io/acme/cool-image"
has elements/custom/signing.bst "  key-name: cool-image"
has Justfile 'BUILD_IMAGE_NAME", "cool-image'
[ -d "$tmp/r/files/custom/usr/share/cool-image" ] || fail "share dir not renamed"
[ ! -d "$tmp/r/files/custom/usr/share/my-image" ] || fail "old share dir remains"
if (cd "$tmp/r" && grep -qF '<image>' README.md docs/iso.md docs/signing.md docs/layered.md); then
  fail "doc placeholders remain"
fi

# Inference from an HTTPS and an SSH remote; default title.
fresh
git -C "$tmp/r" remote add origin https://github.com/Foo/my-distro.git
(cd "$tmp/r" && scripts/setup.sh >/dev/null)
has project.conf "name: my-distro"
has elements/oci/image-base.bst "  image-owner: foo"
has elements/oci/image-base.bst "  image-title: My Distro"

fresh
git -C "$tmp/r" remote add origin git@github.com:Bar/spin-os.git
(cd "$tmp/r" && scripts/setup.sh >/dev/null)
has project.conf "name: spin-os"
has elements/oci/image-base.bst "  image-owner: bar"
has elements/oci/image-base.bst "  image-title: Spin Os"

# Rejections leave the files untouched.
fresh
for args in "acme bst-image-template" "acme Bad/Name" "-x img" "acme _img"; do
  # shellcheck disable=SC2086
  if (cd "$tmp/r" && scripts/setup.sh $args >/dev/null 2>&1); then
    fail "must reject: $args"
  fi
done
# No remote and no args must fail too.
if (cd "$tmp/r" && scripts/setup.sh >/dev/null 2>&1); then fail "no names must fail"; fi
[ "$(isset)" = false ] || fail "rejected runs must not set up"
(cd "$tmp/r" && git diff --quiet) || fail "rejected runs changed files"

echo ok
