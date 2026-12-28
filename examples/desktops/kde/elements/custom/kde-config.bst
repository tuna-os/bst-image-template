# Minimal KDE Plasma greeter and session configuration on top of Bluefin's base.
#
# Bluefin/Dakota already ships systemd's default.target (-> graphical.target),
# dbus.service/dbus.socket, sysusers.d entries for messagebus/polkitd/rtkit,
# /etc/ld.so.conf (include ld.so.conf.d/*.conf), /etc/pam.d/{other,system-auth,
# login}, setuid unix_chkpwd, and 80-network.preset.
# This element adds only the KDE-specific configuration so no files overlap.
kind: manual

sources:
  - kind: local
    path: files/kde-config

build-depends:
  - dakota.bst:core/sandbox-tools.bst

depends:
  - freedesktop-sdk.bst:public-stacks/runtime-minimal.bst

variables:
  strip-binaries: ""

config:
  install-commands:
    - install -Dm644 etc/sddm.conf.d/wayland.conf "%{install-root}%{sysconfdir}/sddm.conf.d/wayland.conf"
    - install -Dm644 etc/pam.d/kde "%{install-root}%{sysconfdir}/pam.d/kde"
    - install -Dm644 etc/pam.d/kde-fingerprint "%{install-root}%{sysconfdir}/pam.d/kde-fingerprint"
    - install -Dm644 etc/pam.d/kde-smartcard "%{install-root}%{sysconfdir}/pam.d/kde-smartcard"
    - install -Dm644 usr/share/pam/security/namespace.conf "%{install-root}%{datadir}/pam/security/namespace.conf"
    - install -Dm644 etc/xdg/plasma-workspace/env/kde-settings.sh "%{install-root}%{sysconfdir}/xdg/plasma-workspace/env/kde-settings.sh"
    - install -Dm644 usr/lib/systemd/system-preset/50-plasma.preset "%{install-root}%{indep-libdir}/systemd/system-preset/50-plasma.preset"
    - install -Dm644 usr/share/kde-settings/kde-profile/default/xdg/kdeglobals "%{install-root}%{datadir}/kde-settings/kde-profile/default/xdg/kdeglobals"
    - |
      install -d "%{install-root}%{indep-libdir}/systemd/system/graphical.target.wants"
      ln -sf sddm.service "%{install-root}%{indep-libdir}/systemd/system/display-manager.service"
      ln -sf ../sddm.service "%{install-root}%{indep-libdir}/systemd/system/graphical.target.wants/sddm.service"
    - |
      install -d "%{install-root}%{indep-libdir}/systemd/system/multi-user.target.wants"
      ln -sf ../NetworkManager.service "%{install-root}%{indep-libdir}/systemd/system/multi-user.target.wants/NetworkManager.service"
      install -d "%{install-root}%{sysconfdir}/systemd/system"
      ln -sf /dev/null "%{install-root}%{sysconfdir}/systemd/system/systemd-networkd.service"
      ln -sf /dev/null "%{install-root}%{sysconfdir}/systemd/system/systemd-networkd.socket"
      ln -sf /dev/null "%{install-root}%{sysconfdir}/systemd/system/systemd-networkd-wait-online.service"

# CAS artifacts drop xattrs; prepare-image.sh runs initial scripts under
# fakecap during oci/image-base.bst so the capability lands in the OCI layer.
public:
  initial-script:
    script: |
      #!/bin/bash
      set -eu
      sysroot="${1}"
      if [ -f "${sysroot}%{bindir}/kwin_wayland" ]; then
        setcap cap_sys_nice+ep "${sysroot}%{bindir}/kwin_wayland"
      fi
