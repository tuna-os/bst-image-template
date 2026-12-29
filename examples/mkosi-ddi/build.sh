#!/usr/bin/env bash
set -euo pipefail

example_dir="$(cd "$(dirname "$0")" && pwd)"
repo_root="$(cd "$example_dir/../.." && pwd -P)"
build_dir="${DDI_BUILD_DIR:-$repo_root/.build-ddi}"

for command in just podman uvx; do
    command -v "$command" >/dev/null || {
        echo "build-ddi: required command not found: $command" >&2
        exit 1
    }
done

build_dir="$(realpath -m "$build_dir")"
case "$build_dir" in
    "$repo_root"/*) ;;
    *)
        echo "build-ddi: DDI_BUILD_DIR must be inside the repository mounted at /src" >&2
        exit 1
        ;;
esac
container_build_dir="/src/${build_dir#"$repo_root"/}"

mkdir -p "$build_dir"
just bst build oci/image.bst
# Remove an earlier run's output: bst refuses a non-empty checkout directory,
# and mkosi without --force keeps an existing image.
rm -rf "$build_dir/oci" "$build_dir/rootfs.tar" "$build_dir/output"
just bst artifact checkout oci/image.bst --directory "$container_build_dir/oci"

image_id="$(podman pull -q "oci:$build_dir/oci")"
container_name="mkosi-ddi-rootfs-$$"
cleanup() {
    status=$?
    trap - EXIT
    if [ -n "${container_name:-}" ]; then
        podman rm -f "$container_name" >/dev/null || status=1
    fi
    exit "$status"
}
trap cleanup EXIT

podman create --name "$container_name" "$image_id" >/dev/null
podman export --output "$build_dir/rootfs.tar" "$container_name"
podman rm "$container_name" >/dev/null
container_name=""

# mkosi v27.1 is published as a systemd/mkosi git tag, not on PyPI.
uvx --from 'mkosi[bootable] @ git+https://github.com/systemd/mkosi@ecf7f5702bb2052b7a69cab3fe7d37bc3b9ad77b' mkosi \
    --directory "$example_dir" \
    --base-tree "$build_dir/rootfs.tar" \
    --output-directory "$build_dir/output" \
    build

mkdir -p "$build_dir/output/sysupdate.d"
cp "$example_dir/sysupdate.d/"*.transfer "$build_dir/output/sysupdate.d/"
echo "DDI artifacts and sysupdate transfer templates: $build_dir/output/"
