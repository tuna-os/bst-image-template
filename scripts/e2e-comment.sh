#!/usr/bin/env bash
# Write the Markdown for a pull request comment with the e2e screenshots.
#
#   scripts/e2e-comment.sh OUTDIR BASE_URL [TITLE] > comment.md
#
# Each OUTDIR/step-NN.png becomes an image at BASE_URL/step-NN.png, so BASE_URL
# is wherever the job published the PNGs. The comment starts with a hidden
# marker, <!-- e2e-screenshots -->, so a job can find it and update it.
# Exits non-zero when OUTDIR has no screenshots.
set -euo pipefail

out="${1:?usage: e2e-comment.sh OUTDIR BASE_URL [TITLE]}"
base="${2:?usage: e2e-comment.sh OUTDIR BASE_URL [TITLE]}"
title="${3:-End-to-end screenshots}"

shopt -s nullglob
shots=("$out"/step-*.png)
[ "${#shots[@]}" -gt 0 ] || { echo "ERROR: no screenshots in $out" >&2; exit 1; }

echo "<!-- e2e-screenshots -->"
echo "## $title"
echo
for f in "${shots[@]}"; do
    name="$(basename "$f")"
    echo "**${name%.png}**"
    echo
    echo "![${name%.png}](${base%/}/$name)"
    echo
done
