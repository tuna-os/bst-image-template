# KDE Plasma, from tuna-os's KDE image (github.com/tuna-os/tromso), as a
# junction. Its freedesktop-sdk, gnome-build-meta and plugin junctions are
# replaced with this project's (Dakota's), so NetworkManager, accountsservice
# and shared libraries have a single copy and come from the cache.
#
# To move it to a newer commit: scripts/pin-junction.sh examples/desktops/kde/elements/kde.bst
kind: junction

sources:
- kind: tar
  url: https://github.com/tuna-os/tromso/archive/b0496043f9bd4431367f4ea8a52973c21c08d395.tar.gz
  ref: 560901a513d1f7801e351ae8284d053182abfd8248e57a6d3a41a75b283e4592

config:
  options:
    arch: '%{arch}'
  overrides:
    freedesktop-sdk.bst: freedesktop-sdk.bst
    gnome-build-meta.bst: gnome-build-meta.bst
    plugins/buildstream-plugins.bst: dakota.bst:plugins/buildstream-plugins.bst
    plugins/buildstream-plugins-community.bst: dakota.bst:plugins/buildstream-plugins-community.bst
