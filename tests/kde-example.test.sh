#!/usr/bin/env bash
# Validates the examples/desktops/kde/ minimal element set, non-clashing
# system configuration, and docs/desktops.md alignment without podman/bst.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
kde="$root/examples/desktops/kde"

fail() { echo "FAIL: $*" >&2; exit 1; }
has_file() { [ -e "$1" ] || fail "missing file: $1"; }
has_text() { grep -qF -- "$2" "$1" || fail "$1 lacks: $2"; }
no_text() { ! grep -qF -- "$2" "$1" || fail "$1 must not contain: $2"; }

# 1. Self-contained KDE example files
for f in \
    "$kde/elements/kde.bst" \
    "$kde/elements/custom/desktop.bst" \
    "$kde/elements/custom/kde-config.bst" \
    "$kde/elements/custom/no-gnome-shell.bst" \
    "$kde/elements/custom/nothing.bst" \
    "$kde/files/kde-config/etc/sddm.conf.d/wayland.conf" \
    "$kde/files/kde-config/etc/pam.d/kde" \
    "$kde/files/kde-config/etc/pam.d/kde-fingerprint" \
    "$kde/files/kde-config/etc/pam.d/kde-smartcard" \
    "$kde/files/kde-config/etc/xdg/plasma-workspace/env/kde-settings.sh" \
    "$kde/files/kde-config/usr/lib/systemd/system-preset/50-plasma.preset" \
    "$kde/files/kde-config/usr/share/kde-settings/kde-profile/default/xdg/kdeglobals" \
    "$kde/files/kde-config/usr/share/pam/security/namespace.conf"; do
    has_file "$f"
done
[ ! -s "$kde/files/kde-config/usr/share/pam/security/namespace.conf" ] ||
    fail "namespace.conf must be empty"

cmp -s "$root/examples/desktops/xfce/elements/custom/no-gnome-shell.bst" \
    "$kde/elements/custom/no-gnome-shell.bst" || fail "no-gnome-shell.bst out of sync with xfce"
cmp -s "$root/examples/desktops/xfce/elements/custom/nothing.bst" \
    "$kde/elements/custom/nothing.bst" || fail "nothing.bst out of sync with xfce"

# 2. kde.bst pinned to a Tromso commit (not the stale b5f00e90 pin) with GBM/fdsdk overrides
grep -Eq '/archive/[0-9a-f]{40}\.tar\.gz' "$kde/elements/kde.bst" || fail "kde.bst is not pinned"
no_text "$kde/elements/kde.bst" "b5f00e90a22d820214e7e1be2eb5ea553f44f8d1"
has_text "$kde/elements/kde.bst" "freedesktop-sdk.bst: freedesktop-sdk.bst"
has_text "$kde/elements/kde.bst" "gnome-build-meta.bst: gnome-build-meta.bst"
has_text "$kde/elements/kde.bst" "plugins/buildstream-plugins.bst: dakota.bst:plugins/buildstream-plugins.bst"
has_text "$kde/elements/kde.bst" "plugins/buildstream-plugins-community.bst: dakota.bst:plugins/buildstream-plugins-community.bst"
no_text "$kde/elements/kde.bst" "core-deps/NetworkManager.bst:"

# 3. custom/desktop.bst has minimal KDE + accountsservice + non-overlapping fonts + config
desktop="$kde/elements/custom/desktop.bst"
for dep in \
    "kde.bst:kde/org.kde.plasma.desktop.bst" \
    "kde.bst:kde/plasma/sddm.bst" \
    "gnome-build-meta.bst:freedesktop-sdk-extra.bst:components/accountsservice.bst" \
    "kde.bst:kde-linux-deps/noto-fonts.bst" \
    "gnome-build-meta.bst:gnomeos-deps/noto-cjk.bst" \
    "freedesktop-sdk.bst:components/dejavu-fonts.bst" \
    "freedesktop-sdk.bst:components/liberation-fonts.bst" \
    "freedesktop-sdk.bst:components/noto-emoji.bst" \
    "kde.bst:tromso/kde-linux-noto-fontconfig.bst" \
    "kde.bst:tromso/ldconfig-paths.bst" \
    "custom/kde-config.bst"; do
    has_text "$desktop" "$dep"
done

# Avoid overlapping font packages and Tromso-only extras
for forbidden in \
    "kde.bst:kde-linux-deps/noto-cjk.bst" \
    "kde.bst:kde-linux-deps/noto-fonts-emoji.bst" \
    "tromso/system-config.bst" \
    "tromso/bluefin-common.bst" \
    "tromso/common.bst" \
    "tromso/brew.bst" \
    "tromso/tailscale.bst" \
    "tromso/fcitx5-cluster.bst" \
    "tromso/multimedia-overrides.bst" \
    "tromso/image-overlay.bst" \
    "oci/initramfs" \
    "kde-linux-system/"; do
    no_text "$desktop" "$forbidden"
done

# 4. custom/kde-config.bst provides non-clashing greeter/session/PAM/setcap config
kcfg="$kde/elements/custom/kde-config.bst"
has_text "$kcfg" "display-manager.service"
has_text "$kcfg" "graphical.target.wants/sddm.service"
has_text "$kcfg" "multi-user.target.wants/NetworkManager.service"
has_text "$kcfg" "systemd-networkd.service"
has_text "$kcfg" "systemd-networkd.socket"
has_text "$kcfg" "systemd-networkd-wait-online.service"
has_text "$kcfg" "setcap cap_sys_nice+ep"
has_text "$kcfg" "kwin_wayland"
has_text "$kcfg" "pam/security/namespace.conf"
no_text "$kcfg" "/etc/security/namespace.conf"

# Must not duplicate Bluefin/Dakota-owned files or include Tromso debug/sshd/dracut/flatpak extras
kcfg_code=$(grep -v '^[[:space:]]*#' "$kcfg")
for no_clash in \
    "default.target" \
    "dbus.service" \
    "dbus.socket" \
    "ld.so.conf" \
    "sddm.service.d/debug.conf" \
    "QT_QUICK_BACKEND=software" \
    "sshd" \
    "dracut" \
    "flatpak"; do
    if grep -qF -- "$no_clash" <<<"$kcfg_code"; then
        fail "$kcfg must not install/configure: $no_clash"
    fi
done
no_text "$kde/files/kde-config/etc/sddm.conf.d/wayland.conf" "QT_QUICK_BACKEND=software"
has_text "$kde/files/kde-config/etc/sddm.conf.d/wayland.conf" "DisplayServer=wayland"
has_text "$kde/files/kde-config/etc/sddm.conf.d/wayland.conf" "kwin_wayland"

# 5. Valid YAML for every KDE .bst file (when PyYAML is available)
if python3 -c 'import yaml' 2>/dev/null; then
    python3 -c '
import pathlib, sys, yaml
for p in sorted(pathlib.Path(sys.argv[1]).rglob("*.bst")):
    doc = yaml.safe_load(p.read_text())
    assert isinstance(doc, dict) and "kind" in doc, f"{p}: invalid bst"
' "$kde/elements"
fi

# 6. docs/desktops.md updated to reflect completed minimal KDE example
no_text "$root/docs/desktops.md" "KDE and COSMIC need"
no_text "$root/docs/desktops.md" "pins an older commit"
no_text "$root/docs/desktops.md" "The example does not yet ship a minimal element set of its own"
no_text "$root/docs/desktops.md" "The Pantheon example includes its own copies"
no_text "$root/docs/desktops.md" "omits \`sshd\` and \`rtkit\`"
no_text "$root/docs/desktops.md" "/etc/security/namespace.conf"
no_text "$root/docs/desktops.md" "four GNOME overrides (\`custom/no-gnome-shell.bst\`"
has_text "$root/docs/desktops.md" "/usr/share/pam/security/namespace.conf"
has_text "$root/docs/desktops.md" "components/rtkit.bst"
has_text "$root/docs/desktops.md" "custom/kde-config.bst"

# 7. CI runs this test
has_text "$root/.github/workflows/e2e.yml" "tests/kde-example.test.sh"

echo ok
