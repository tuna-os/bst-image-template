#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
workflow="${MKOSI_DDI_WORKFLOW:-$root/.github/workflows/mkosi-ddi.yml}"
tmp="$(mktemp -d)"
host_build_dir="$(mktemp -d "$root/.mkosi-ddi-test.XXXXXX")"
trap 'rm -rf "$tmp" "$host_build_dir"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }
podman_setup_line="$(grep -nF -- '- name: Set up Podman' "$workflow" | cut -d: -f1 || true)"
disk_cleanup_line="$(grep -nF -- '- name: Free disk space' "$workflow" | cut -d: -f1 || true)"
uv_setup_line="$(grep -nF -- '- name: Set up uv' "$workflow" | cut -d: -f1 || true)"
mkosi_check_line="$(grep -nF -- 'mkosi --version' "$workflow" | cut -d: -f1 || true)"
build_line="$(grep -nF -- '- name: Build DDI and boot it in QEMU' "$workflow" | cut -d: -f1 || true)"
[[ -n "$podman_setup_line" && -n "$disk_cleanup_line" ]] \
    || fail "workflow is missing Podman setup or disk cleanup"
((podman_setup_line < disk_cleanup_line)) \
    || fail "Podman setup must run before disk cleanup"
[[ -n "$uv_setup_line" && -n "$mkosi_check_line" && -n "$build_line" ]] \
    || fail "workflow is missing the mkosi preflight or DDI build"
((uv_setup_line < mkosi_check_line && mkosi_check_line < build_line)) \
    || fail "mkosi preflight must run after uv setup and before the DDI build"
grep -qF "uvx --from 'mkosi[bootable] @ git+https://github.com/systemd/mkosi@ecf7f5702bb2052b7a69cab3fe7d37bc3b9ad77b' mkosi --version" "$workflow" \
    || fail "workflow preflight does not validate the pinned mkosi version"

mkdir -p "$tmp/bin"
export MOCK_LOG="$tmp/commands.log"
export MOCK_BUILD_DIR="$host_build_dir"
export MOCK_CONTAINER_BUILD_DIR="/src/${host_build_dir#"$root"/}"

cat > "$tmp/bin/just" <<'EOF'
#!/usr/bin/env bash
printf 'just %s\n' "$*" >> "$MOCK_LOG"
if [[ "$*" == *"artifact checkout"* ]]; then
    directory="${*: -1}"
    [[ "$directory" == "$MOCK_CONTAINER_BUILD_DIR/oci" ]] || {
        echo "checkout path is not inside the /src mount: $directory" >&2
        exit 1
    }
    # Like BuildStream, refuse to check out into a non-empty directory.
    if [ -n "$(ls -A "$MOCK_BUILD_DIR/oci" 2>/dev/null)" ]; then
        echo "Destination directory '$directory' not empty" >&2
        exit 255
    fi
    mkdir -p "$MOCK_BUILD_DIR/oci"
    touch "$MOCK_BUILD_DIR/oci/index.json"
fi
EOF

cat > "$tmp/bin/podman" <<'EOF'
#!/usr/bin/env bash
printf 'podman %s\n' "$*" >> "$MOCK_LOG"
case "$1" in
    pull) echo sha256:0123456789abcdef ;;
    export)
        while [ "$#" -gt 0 ]; do
            if [ "$1" = --output ]; then touch "$2"; break; fi
            shift
        done
        ;;
esac
EOF

cat > "$tmp/bin/uvx" <<'EOF'
#!/usr/bin/env bash
printf 'uvx %s\n' "$*" >> "$MOCK_LOG"
if [ -e "$MOCK_BUILD_DIR/output/stale" ]; then
    echo "output of an earlier run is still there" >&2
    exit 1
fi
EOF
chmod +x "$tmp/bin/"*

PATH="$tmp/bin:$PATH" DDI_BUILD_DIR="$MOCK_BUILD_DIR" \
    "$root/examples/mkosi-ddi/build.sh" || fail "build script failed with mocked tools"

grep -qF 'just bst build oci/image.bst' "$MOCK_LOG" || fail "did not build the bootc image element"
grep -qF "artifact checkout oci/image.bst --directory $MOCK_CONTAINER_BUILD_DIR/oci" "$MOCK_LOG" \
    || fail "did not checkout the composed image into the /src-mounted build directory"
grep -qF 'podman export' "$MOCK_LOG" || fail "did not export the image rootfs"
grep -qF 'mkosi[bootable] @ git+https://github.com/systemd/mkosi@ecf7f5702bb2052b7a69cab3fe7d37bc3b9ad77b' "$MOCK_LOG" \
    || fail "mkosi is not pinned to the v27.1 upstream commit with bootable support"
grep -qF -- "--base-tree $MOCK_BUILD_DIR/rootfs.tar" "$MOCK_LOG" \
    || fail "did not pass the exported rootfs to mkosi"
grep -qF -- "--output-directory $MOCK_BUILD_DIR/output" "$MOCK_LOG" \
    || fail "did not set the DDI output directory"
test -f "$MOCK_BUILD_DIR/output/sysupdate.d/10-root.transfer" \
    || fail "did not publish the sysupdate transfer templates"

touch "$MOCK_BUILD_DIR/output/stale" "$MOCK_BUILD_DIR/unrelated"
PATH="$tmp/bin:$PATH" DDI_BUILD_DIR="$MOCK_BUILD_DIR" \
    "$root/examples/mkosi-ddi/build.sh" || fail "second build into the same DDI_BUILD_DIR failed"
test ! -e "$MOCK_BUILD_DIR/output/stale" || fail "kept the output of an earlier run"
test -f "$MOCK_BUILD_DIR/unrelated" || fail "removed an unrelated file from DDI_BUILD_DIR"
: > "$MOCK_LOG"
if PATH="$tmp/bin:$PATH" DDI_BUILD_DIR="$tmp/outside-build" \
    "$root/examples/mkosi-ddi/build.sh" >/dev/null 2>&1; then
    fail "accepted DDI_BUILD_DIR outside the /src-mounted repository"
fi
[ ! -s "$MOCK_LOG" ] || fail "ran BuildStream for an invalid DDI_BUILD_DIR"
grep -qF 'SplitArtifacts=partitions,uki,repart-definitions,roothash' \
    "$root/examples/mkosi-ddi/mkosi.conf" || fail "split artifacts are not configured"
grep -qF 'Checksum=yes' "$root/examples/mkosi-ddi/mkosi.conf" || fail "checksums are not configured"
grep -qF 'Distribution=custom' "$root/examples/mkosi-ddi/mkosi.conf" || fail "mkosi can install packages"
grep -qF 'Packages=' "$root/examples/mkosi-ddi/mkosi.conf" || fail "package installation is not disabled"

# mkosi appends _<ImageVersion> only to its default output name, and repart adds
# the partition type to each split file name.
! grep -q '^Output=' "$root/examples/mkosi-ddi/mkosi.conf" || fail "Output= drops the version from file names"
grep -qxF 'MatchPattern=my-image_@v.root-x86-64.raw' \
    "$root/examples/mkosi-ddi/sysupdate.d/10-root.transfer" || fail "root transfer misses the split file name"
grep -qxF 'MatchPattern=my-image_@v.root-x86-64-verity.raw' \
    "$root/examples/mkosi-ddi/sysupdate.d/20-verity.transfer" || fail "verity transfer misses the split file name"
grep -qF -- "-name 'my-image*.root-x86-64.raw'" "$workflow" \
    || fail "workflow does not look for the split root partition"

bash "$root/scripts/check-examples.sh" mkosi-ddi >/dev/null \
    || fail "check-examples.sh does not cover the DDI example"

echo ok
