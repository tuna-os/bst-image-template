#!/usr/bin/env bash
# Tests scripts/setup.sh and scripts/is-set-up.sh in a temporary copy.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
# These tests start from the template's names, which a set-up copy has not.
# Do not ask is-set-up.sh here: it is one of the scripts under test.
if ! grep -q 'ghcr.io/my-org/my-image' "$root/elements/custom/os-release.bst"; then
  echo "SKIP: setup.test.sh: this repository is already set up"
  exit 0
fi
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
if (cd "$tmp/r" && grep -qF '<image>' README.md docs/iso.md docs/signing.md docs/layered.md docs/e2e.md); then
  fail "doc placeholders remain"
fi
has docs/e2e.md "just e2e-install .build-iso/cool-image-live.iso e2e-out"
has docs/e2e.md "just e2e-screenshots .build-iso/cool-image-live.iso e2e-out"
if grep -qF my-image-live.iso "$tmp/r/docs/e2e.md"; then fail "docs/e2e.md names my-image-live.iso"; fi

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

# BuildStream refuses a dot or a leading digit in the project name, so
# project.conf gets a derived one. Everything else keeps the real name.
for case in "my.os my-os" "2os image-2os"; do
  read -r image project <<<"$case"
  fresh
  (cd "$tmp/r" && scripts/setup.sh acme "$image" >/dev/null)
  name=$(sed -n 's/^name: //p' "$tmp/r/project.conf")
  [[ "$name" =~ ^[A-Za-z_][A-Za-z0-9_-]*$ ]] || fail "invalid project name: $name"
  [ "$name" = "$project" ] || fail "project name for $image: $name"
  has elements/oci/image-base.bst "  image-repo: $image"
  has elements/custom/os-release.bst "ghcr.io/acme/$image\""
done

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

# A title is written literally, also with sed's own characters, and the
# files stay valid YAML (checked where PyYAML is there, as on CI runners).
# shellcheck disable=SC2016
yaml_title() {
  python3 -c 'import yaml' 2>/dev/null || return 0
  (cd "$tmp/r" && python3 -c '
import sys, yaml
base = yaml.safe_load(open("elements/oci/image-base.bst"))
rel = yaml.safe_load(open("elements/custom/os-release.bst"))
assert base["variables"]["image-title"] == sys.argv[1]
assert rel["environment"]["IMAGE_PRETTY_NAME"] == sys.argv[1]
' "$1") || fail "bad YAML for title: $1"
}
for title in 'R&D OS' 'A | B' 'C# & F|G (beta), 100% [new]:x'; do
  fresh
  (cd "$tmp/r" && scripts/setup.sh acme cool "$title" >/dev/null) || fail "must accept: $title"
  has elements/oci/image-base.bst "  image-title: $title"
  has elements/custom/os-release.bst "  IMAGE_PRETTY_NAME: \"$title\""
  yaml_title "$title"
done

# Titles that the files cannot hold are rejected before any change.
fresh
# shellcheck disable=SC2016
for title in 'My "Best" OS' 'Back\slash' 'Cost $HOME' 'A `id` B' $'Two\nLines' $'Tab\tOS' \
  "Bob's OS" 'A %{b} C' 'Name: OS' 'OS:' 'My #1 OS' '[OS]' '& OS' '| OS' ' OS' 'OS '; do
  if (cd "$tmp/r" && scripts/setup.sh acme cool "$title" >/dev/null 2>&1); then
    fail "must reject title: $title"
  fi
  (cd "$tmp/r" && git diff --quiet) || fail "rejected title changed files: $title"
done

echo ok
