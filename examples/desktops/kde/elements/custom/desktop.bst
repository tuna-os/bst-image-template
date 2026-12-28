# The desktop: minimal KDE Plasma from tuna-os's KDE image, with SDDM,
# accountsservice, Noto/DejaVu/Liberation fonts, ldconfig path drop-in, and
# minimal KDE session/PAM/SDDM configuration.
#
# Bluefin's base (dakota.bst:oci/layers/bluefin-stack.bst) already provides
# systemd, dbus, polkit, mesa, pipewire, wireplumber, and NetworkManager
# (shared with plasma-nm through kde.bst's gnome-build-meta.bst override).
kind: stack

depends:
  - kde.bst:kde/org.kde.plasma.desktop.bst
  - kde.bst:kde/plasma/sddm.bst
  - gnome-build-meta.bst:freedesktop-sdk-extra.bst:components/accountsservice.bst
  - kde.bst:kde-linux-deps/noto-fonts.bst
  - gnome-build-meta.bst:gnomeos-deps/noto-cjk.bst
  - freedesktop-sdk.bst:components/dejavu-fonts.bst
  - freedesktop-sdk.bst:components/liberation-fonts.bst
  - freedesktop-sdk.bst:components/noto-emoji.bst
  - kde.bst:tromso/kde-linux-noto-fontconfig.bst
  - kde.bst:tromso/ldconfig-paths.bst
  - custom/kde-config.bst
