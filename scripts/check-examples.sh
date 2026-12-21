#!/usr/bin/env bash
# Check that the examples still work with the current template. Desktop
# examples are checked with `bst show`; mkosi-ddi is checked for its required
# pinned mkosi configuration and output inputs.
#
#   scripts/check-examples.sh              # every example
#   scripts/check-examples.sh xfce kde     # some of them
#
# Runs bst through `just bst`, so it needs podman and just.
set -euo pipefail
cd "$(dirname "$0")/.."

# Examples that only make sense on top of another one.
declare -A base=([explicit-base]=xfce)

# What an example needs added to project.conf (docs/desktops.md says the
# same). Tuna Desktop's repository is a fork of Dakota, and its project is
# also called "bluefin": marking the junction internal keeps the two apart.
declare -A conf=([tuna-desktop]=$'\njunctions:\n  internal:\n  - tuna-desktop.bst\n')

if [ $# -eq 0 ]; then
    mapfile -t examples < <(find examples/desktops -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | sort)
    set -- "${examples[@]}" mkosi-ddi
fi

failed=()
for name in "$@"; do
    if [ "$name" = mkosi-ddi ]; then
        dir=examples/mkosi-ddi
        echo "::group::${name}"
        if [ -x "$dir/build.sh" ] \
            && grep -q '^Distribution=custom$' "$dir/mkosi.conf" \
            && grep -q '^Packages=$' "$dir/mkosi.conf" \
            && grep -q '^Format=disk$' "$dir/mkosi.conf" \
            && grep -q '^SplitArtifacts=partitions,uki,repart-definitions,roothash$' "$dir/mkosi.conf" \
            && grep -q '^Checksum=yes$' "$dir/mkosi.conf" \
            && grep -q 'mkosi\[bootable\] @ git+https://github.com/systemd/mkosi@ecf7f5702bb2052b7a69cab3fe7d37bc3b9ad77b' "$dir/build.sh" \
            && [ -f "$dir/mkosi.repart/00-esp.conf" ] \
            && [ -f "$dir/mkosi.repart/10-root.conf" ] \
            && [ -n "$(find "$dir/sysupdate.d" -name '*.transfer' -print -quit)" ]; then
            echo "check-examples: ${name}: OK"
        else
            echo "check-examples: ${name}: FAILED" >&2
            failed+=("$name")
        fi
        echo "::endgroup::"
        continue
    fi

    dir="examples/desktops/${name}"
    [ -d "$dir" ] || { echo "check-examples: no example '${name}'" >&2; exit 2; }
    echo "::group::${name}"
    tmp=$(mktemp -d)
    git ls-files -z | xargs -0 cp --parents -t "$tmp"
    for layer in ${base[$name]:-} "$name"; do
        cp -r "examples/desktops/${layer}/." "$tmp/"
        printf '%s' "${conf[$layer]:-}" >> "$tmp/project.conf"
    done
    # The elements this example adds, as bst names them.
    mapfile -t targets < <(cd "$dir/elements" && find . -name '*.bst' | sed 's#^\./##' | sort)
    junctions=()
    shown=()
    for t in "${targets[@]}"; do
        if grep -q '^kind: junction' "$dir/elements/$t"; then
            junctions+=("$t")
        else
            shown+=("$t")
        fi
    done
    for j in "${junctions[@]}"; do
        if ! grep -Eq '/archive/[0-9a-f]{40}\.tar\.gz' "$tmp/elements/$j"; then
            echo "check-examples: ${name}: elements/${j} is not pinned; run scripts/pin-junction.sh on it" >&2
        fi
    done
    if (cd "$tmp" && just bst show --deps all --format '%{name}' "${shown[@]}" >/dev/null); then
        echo "check-examples: ${name}: OK"
    else
        echo "check-examples: ${name}: FAILED" >&2
        failed+=("$name")
    fi
    rm -rf "$tmp"
    echo "::endgroup::"
done

if [ ${#failed[@]} -gt 0 ]; then
    echo "check-examples: failed: ${failed[*]}" >&2
    exit 1
fi
