# Other desktops

This template builds Bluefin, and Bluefin's desktop is GNOME. You can
change that in two ways:

1. **[Add a session next to GNOME](#pattern-1-add-a-session-next-to-gnome).**
   GNOME stays. Your desktop shows up in the session menu of the login
   screen. All of Bluefin still comes from the cache. You build only the
   new desktop.
2. **[Replace GNOME](#pattern-2-replace-gnome).** The image keeps Bluefin's
   base: the kernel and boot layer, system services, GTK and the other
   libraries, and Bluefin's tools. GNOME Shell goes, and another desktop
   comes in. The base still comes from the cache. You build the new
   desktop, plus some stacks that take seconds.

The example files are in [`examples/desktops/`](../examples/desktops), one
folder per desktop. Each folder has the same layout as the repository, so
`cp -r examples/desktops/<name>/. .` puts its files in place. They were
checked with `bst show` and `bst artifact show` against the Dakota commit in
`elements/dakota.bst`, and the niri elements were built. The numbers below
come from those checks. The two patterns are independent: use one, or both.

## What in Bluefin is GNOME

Dakota's image stack is `dakota.bst:oci/layers/bluefin-stack.bst`. It has
two big parts:

| Part | Element | What it holds |
| --- | --- | --- |
| GNOME OS base | `gnome-build-meta.bst:gnomeos-deps/deps.bst` | system services, firmware, NetworkManager, PipeWire, Flatpak, IBus, fonts, portals, `sdk-platform.bst` (GLib, GTK 3 and 4, libadwaita, GStreamer), **and** GNOME's core stacks |
| Bluefin | `dakota.bst:bluefin/deps.bst` | brew, Tailscale, Ghostty, uupd, ujust, podman, Incus, virtualization, PAM setup, wallpapers, **and** the GNOME Shell extensions |

The GNOME desktop itself is in a few elements:

| Element | Holds |
| --- | --- |
| `gnome-build-meta.bst:core/meta-gnome-core-shell.bst` | GNOME Shell, Mutter, GDM, gnome-session, Settings, the settings daemon, Initial Setup, Tour, Orca, GVfs, Rygel |
| `dakota.bst:core/meta-gnome-core-apps.bst` | Nautilus and Disks (Dakota's version of GNOME's app stack) |
| `dakota.bst:bluefin/gnome-shell-extensions.bst` | Bluefin's GNOME Shell extensions |
| `dakota.bst:bluefin/nautilus-python.bst` | the Nautilus plugin for Python |

Everything else is a base that any desktop can use. The kernel, modules
and initramfs are not in this stack at all. They are in Dakota's boot
layer (`dakota.bst:oci/layers/boot.bst`), which `oci/image.bst` adds on top.

There are no ready-made compositors to reuse. freedesktop-sdk has Weston,
but no sway, labwc, niri, wlroots, greetd, waybar or fuzzel, and
gnome-build-meta has none either. You build the desktop from source, or
you take the elements from one of the
[sister repositories](#sister-repositories).

## Pattern 1: add a session next to GNOME

This example adds [niri](https://github.com/niri-wm/niri), a scrollable
tiling Wayland compositor. The elements come from
[zirconium-hawaii](https://github.com/zirconium-dev/zirconium-hawaii), a
niri image built with BuildStream.

### 1. The cargo element kind

`xwayland-satellite.bst` uses `kind: cargo`. The template's `project.conf`
already allows it, and sets `url: crates:crates` for every `cargo2` source.

### 2. Add the elements

Copy the three files from `examples/desktops/niri/`:

```sh
cp -r examples/desktops/niri/. .
```

- `elements/custom/niri.bst`
- `elements/custom/xwayland-satellite.bst` (runs X11 programs; niri starts
  it when it finds it in `PATH`)
- `elements/custom/libdisplay-info-0.3-static.bst` (see below)

They are long, because the `cargo2` source lists every Rust crate from
`Cargo.lock` (476 for niri). Here is `niri.bst` without that list:

```yaml
# niri, a scrollable-tiling Wayland compositor, built from source with
# cargo. It adds a "Niri" session to GDM's session menu, next to GNOME.
# Adapted from zirconium-dev/zirconium-hawaii (elements/desktop/niri.bst).
#
# To update: change ref (or run `just bst source track custom/niri.bst`),
# then regenerate the cargo2 crate list from niri's Cargo.lock.
#
# niri links libdisplay-info 0.3 statically (custom/libdisplay-info-0.3-static.bst):
# its Rust bindings do not accept the 0.4 that freedesktop-sdk and
# gnome-build-meta ship.
kind: manual

sources:
- kind: git_repo
  url: github:niri-wm/niri.git
  track: v*
  exclude:
  - "*-beta*"
  - "*-rc*"
  - "*-alpha*"
  ref: v26.04-0-g8ed0da44d974c32c6877d2f4630c314da0717ecb
- kind: cargo2
  url: crates:crates
  ref:
  - kind: registry
    name: accesskit
    version: 0.21.1
    sha: cf203f9d3bd8f29f98833d1fbef628df18f759248a547e7e01cfbf63cda36a99
  # ... one entry per crate in Cargo.lock (and two git entries for smithay) ...

build-depends:
- freedesktop-sdk.bst:public-stacks/buildsystem-rust.bst
- freedesktop-sdk.bst:components/pkg-config.bst
- freedesktop-sdk.bst:components/mesa-headers.bst
- freedesktop-sdk.bst:extensions/mesa/libdrm.bst
- freedesktop-sdk.bst:components/dummy-gbm.bst
- freedesktop-sdk.bst:components/libinput.bst
- custom/libdisplay-info-0.3-static.bst
- freedesktop-sdk.bst:components/llvm.bst
- freedesktop-sdk.bst:components/libseat.bst
- freedesktop-sdk.bst:components/git.bst
# sed for the default config below
- freedesktop-sdk.bst:components/sed.bst

depends:
- freedesktop-sdk.bst:components/cairo.bst
- freedesktop-sdk.bst:components/pango.bst
- freedesktop-sdk.bst:components/pixman.bst
- freedesktop-sdk.bst:components/libseat.bst
- freedesktop-sdk.bst:components/libxkbcommon.bst
- freedesktop-sdk.bst:components/pipewire.bst
- freedesktop-sdk.bst:components/glib.bst
- freedesktop-sdk.bst:components/libinput.bst

variables:
  bash-completions-dir: "%{datadir}/bash-completion/completions"
  fish-completions-dir: "%{datadir}/fish/vendor_completions.d"
  zsh-completions-dir: "%{datadir}/zsh/site-functions"

environment:
  MAXJOBS: '%{max-jobs}'
  # libdisplay-info 0.3 (static) before the system's 0.4
  PKG_CONFIG_PATH: /usr/lib/niri/libdisplay-info-0.3/lib/pkgconfig

environment-nocache:
- MAXJOBS

config:
  build-commands:
  - cargo build --release --features default --frozen --offline --jobs "${MAXJOBS}"

  install-commands:
  - |
    install -Dm755 target/release/niri resources/niri-session -t "%{install-root}%{bindir}"
    install -Dm644 resources/niri.service  resources/niri-shutdown.target -t "%{install-root}/usr/lib/systemd/user/"
    install -Dm644 resources/niri.desktop -t "%{install-root}%{datadir}/wayland-sessions/"
    install -Dm644 resources/niri-portals.conf -t "%{install-root}%{datadir}/xdg-desktop-portal/"
  - |
    mkdir -p %{install-root}%{bash-completions-dir} \
      %{install-root}%{fish-completions-dir} \
      %{install-root}%{zsh-completions-dir}
    target/release/niri completions bash > "%{install-root}%{bash-completions-dir}/niri"
    target/release/niri completions fish > "%{install-root}%{fish-completions-dir}/niri.fish"
    target/release/niri completions zsh > "%{install-root}%{zsh-completions-dir}/_niri"
  - |
    # A system-wide default config (/etc/niri/config.kdl), used until the
    # user writes ~/.config/niri/config.kdl. It is niri's own default
    # config with Bluefin's terminal (Ghostty) and without the programs
    # that the image does not ship (waybar, fuzzel, swaylock).
    install -d "%{install-root}%{sysconfdir}/niri"
    sed -e 's/^spawn-at-startup "waybar"/\/\/ spawn-at-startup "waybar"/' \
        -e 's/alacritty/ghostty/g' \
        -e 's/^\( *\)\(Mod+D .*fuzzel\)/\1\/-\2/' \
        -e 's/^\( *\)\(Super+Alt+L .*swaylock\)/\1\/-\2/' \
        resources/default-config.kdl > "%{install-root}%{sysconfdir}/niri/config.kdl"
    target/release/niri validate -c "%{install-root}%{sysconfdir}/niri/config.kdl"
  - |
    %{install-extra}
```

niri's Rust bindings for libdisplay-info accept only versions below 0.4,
and freedesktop-sdk and gnome-build-meta both ship 0.4.0. So niri links
its own static copy of 0.3, which never reaches the image.
`custom/libdisplay-info-0.3-static.bst`:

```yaml
# libdisplay-info 0.3 as a static library, for niri only.
#
# niri 26.04 locks the libdisplay-info-sys 0.3.0 crate, which asks
# pkg-config for libdisplay-info >= 0.1.0, < 0.4.0. freedesktop-sdk and
# gnome-build-meta both ship 0.4.0. So niri links this copy statically. It
# installs to its own prefix and is a build dependency of niri only, so it
# never reaches the image. The same fix as tuna-os/brussels'
# xfce-linux/libdisplay-info-0.3-static.bst (for xfwl4).
#
# Drop this element when niri moves to libdisplay-info 0.4.
kind: meson

build-depends:
- freedesktop-sdk.bst:public-stacks/buildsystem-meson.bst
- freedesktop-sdk.bst:components/hwdata.bst

variables:
  prefix: /usr/lib/niri/libdisplay-info-0.3
  lib: lib
  meson-local: -Ddefault_library=static

sources:
- kind: git_repo
  url: freedesktop:emersion/libdisplay-info.git
  track: 0.3.*
  ref: 0.3.0-0-g47a5590e9c4eb35d67651b8c05a55f1a48259329
```

What the files do:

- `niri.desktop` goes to `/usr/share/wayland-sessions/`. GDM lists every
  file there in its session menu.
- `niri-portals.conf` picks the GNOME and GTK portals, which Bluefin
  already has. niri implements Mutter's screen-cast interface, so screen
  sharing works through the GNOME portal.
- `/etc/niri/config.kdl` is the default configuration. The build checks it
  with `niri validate`.

### 3. Add them to the image

In `elements/custom/deps.bst`:

```yaml
depends:
  - custom/files.bst

  # A niri session in the login screen
  - custom/niri.bst
  - custom/xwayland-satellite.bst
```

### 4. Check and build

```sh
just bst show custom/niri.bst
just check-cache
just bst build custom/niri.bst custom/xwayland-satellite.bst
just build
```

`just check-cache` shows the same list as for the plain template, plus
`custom/niri.bst`, `custom/xwayland-satellite.bst` and
`custom/libdisplay-info-0.3-static.bst`: 23 of 1,216 elements to build,
instead of 20 of 1,212. Every build dependency (Rust,
LLVM, Mesa, libinput, ...) comes from the cache. On a 12-core machine the
three elements built in about 6 minutes (niri: 4.5 minutes, including
`niri validate` on the default config). The niri build needs about 7 GB
of free space in the BuildStream cache while it runs. If it fails with
"Insufficient storage quota", free some disk space. BuildStream keeps 5%
of the disk free by default (`reserved-disk-space` under `cache:` in its
configuration).

### 5. Use it

Log out. In GDM, select your user, click the gear button and pick
**Niri**. Press Super+T for a terminal. Press Super+Shift+/ to see the
keys.

### What you still need to add

niri is a compositor, not a whole desktop. GNOME Shell gave you a panel,
a launcher, notifications, a lock screen and a polkit agent. In the niri
session none of these run. Package them like `niri.bst`. zirconium-hawaii
has elements for several (`desktop/quickshell.bst`, `desktop/foot.bst`,
`desktop/dux-shell.bst`).

You can add any other compositor the same way: build it, install its
`.desktop` file to `/usr/share/wayland-sessions/`, and list it in
`custom/deps.bst`.

## Pattern 2: replace GNOME

### How it works

Each GNOME desktop element from the [table above](#what-in-bluefin-is-gnome)
gets a replacement through `overrides:` in `elements/dakota.bst`:

| Element | Replaced with |
| --- | --- |
| `gnome-build-meta.bst:core/meta-gnome-core-shell.bst` | `custom/no-gnome-shell.bst`: the reusable parts of that stack (GVfs, Orca, icons, schemas), plus what Bluefin got only through GNOME (printing, power profiles, Xwayland) |
| `core/meta-gnome-core-apps.bst` | `custom/nothing.bst`, an empty stack |
| `bluefin/gnome-shell-extensions.bst` | `custom/nothing.bst` |
| `bluefin/nautilus-python.bst` | `custom/nothing.bst` |

Your desktop then goes into `custom/deps.bst`, like any other package.
`oci/layers/stack.bst` stays as it is: it still uses Dakota's
`bluefin-stack.bst`, with Dakota's integration commands.

### What it costs

An override changes the cache key of the replaced element and of every
element that depends on it, and nothing else. Here, the elements that
depend on the four replaced ones are stacks, plus one small meson element
that installs a file (`gnomeos-deps/gnome-mimeapps.bst`). So no Dakota
package compiles again.

What `just check-cache` reported for `oci/image.bst`:

| Image | Elements | From the cache | Built |
| --- | --- | --- | --- |
| The template as it is | 1,212 | 1,192 | 20: 8 for the os-release override (initramfs and boot layer assembly), 8 of your own elements (`custom/files.bst`, `custom/deps.bst`, the stacks and the image assembly), `bluefin/deps.bst`, `bluefin-stack.bst`, and 2 Bluefin GNOME Shell extension elements that Dakota's cache did not have |
| GNOME removed, no desktop yet | 1,107 | 1,084 | 23: the same 8 for os-release, the same 8 of your own, 4 of Dakota's stacks (`core.bst`, `gnomeos-deps/deps.bst`, `bluefin/deps.bst`, `bluefin-stack.bst`) and `gnome-mimeapps.bst`, and your 2 new stacks |
| GNOME replaced with XFCE (this example) | 1,189 | 1,133 | 56: the 23 above, `custom/desktop.bst`, and 32 XFCE elements from Brussels |

What still comes from the cache: all of freedesktop-sdk and
gnome-build-meta (GLib, GTK, Mesa, PipeWire, NetworkManager, systemd,
...), all of Bluefin's own packages, the kernel and Dakota's boot layer
(its initramfs is assembled again, without compiling, because of the
os-release override the template already has). What you build: your
desktop's own elements. For XFCE that is 32 C programs and libraries.

### 1. Add the replacements

The XFCE example's files are in `examples/desktops/xfce/`. Copy them all
(the replacements below, the Brussels junction and the desktop):

```sh
cp -r examples/desktops/xfce/. .
```

`elements/custom/no-gnome-shell.bst`:

```yaml
# Takes the place of gnome-build-meta's core/meta-gnome-core-shell.bst (see
# the overrides in elements/dakota.bst): Bluefin without GNOME Shell, Mutter,
# GDM, gnome-session, Settings, Initial Setup and Tour.
#
# It keeps the parts of that stack that any desktop can use, and adds back
# what Bluefin got only through GNOME Shell and Settings. All of these are
# in Dakota's cache.
kind: stack
depends:
# From core/meta-gnome-core-shell.bst
- gnome-build-meta.bst:core/gvfs-daemon.bst
- gnome-build-meta.bst:core/orca.bst
- gnome-build-meta.bst:sdk/adwaita-icon-theme.bst
- gnome-build-meta.bst:sdk/glib-networking.bst
- gnome-build-meta.bst:sdk/gsettings-desktop-schemas.bst

# Pulled in by GNOME Shell and Settings, useful for any desktop
- gnome-build-meta.bst:core-deps/power-profiles-daemon.bst
- freedesktop-sdk.bst:components/xwayland.bst
- freedesktop-sdk.bst:components/cups-daemon.bst
- freedesktop-sdk.bst:components/cups-filters.bst
- gnome-build-meta.bst:core-deps/system-config-printer.bst
```

`elements/custom/nothing.bst`:

```yaml
# An empty stack. elements/dakota.bst puts it in place of the Bluefin
# elements that only make sense with GNOME.
kind: stack
```

### 2. Add the overrides

In `elements/dakota.bst`, under `config: overrides:`, next to the
os-release override:

```yaml
config:
  options:
    arch: '%{arch}'
  overrides:
    # Your os-release and image-info.json in place of Bluefin's. Only the
    # elements that stage it rebuild: the stacks and the image assembly.
    oci/os-release.bst: custom/os-release.bst

    # No GNOME desktop (docs/desktops.md, pattern 2). These replace GNOME
    # Shell (with GDM, Settings, Initial Setup), Dakota's GNOME apps, and
    # Bluefin's GNOME Shell extensions and Nautilus plugin. Only the stacks
    # that depend on them get new keys (seconds to build, no compiling);
    # every other Dakota element still comes from the cache.
    gnome-build-meta.bst:core/meta-gnome-core-shell.bst: custom/no-gnome-shell.bst
    core/meta-gnome-core-apps.bst: custom/nothing.bst
    bluefin/gnome-shell-extensions.bst: custom/nothing.bst
    bluefin/nautilus-python.bst: custom/nothing.bst
```

The first key reaches through Dakota into its gnome-build-meta junction.
The other three are Dakota's own elements.

Check that GNOME Shell is gone:

```sh
just bst show --deps all --format '%{name}' oci/image.bst \
  | grep -E 'core/(gnome-shell|mutter|gdm|gnome-session|gnome-control-center|nautilus)\.bst'
```

Before you add a desktop, this prints nothing. (The GDM login screen in
step 3 brings some of them back.)

### 3. Add the desktop

This example uses XFCE on Wayland (the xfwl4 compositor) from
[Brussels](https://github.com/tuna-os/brussels). Instead of copying
Brussels' XFCE elements, the image junctions Brussels and uses its elements
directly. The junction replaces Brussels' own freedesktop-sdk and
gnome-build-meta junctions with this project's. Then XFCE builds against
Dakota's libraries, and the image holds one copy of each library.

`elements/brussels.bst`:

```yaml
# tuna-os/brussels (XFCE on Wayland, with the xfwl4 compositor), as a
# junction: this image uses its XFCE elements and nothing else from it.
#
# Brussels has its own freedesktop-sdk and gnome-build-meta junctions. The
# overrides below replace them with this project's (Dakota's), so XFCE
# builds against the same libraries as the rest of the image and the
# image holds one copy of each. Brussels' elements then get new cache
# keys: you build XFCE (about 40 elements) yourself, but every
# freedesktop-sdk and gnome-build-meta element still comes from the cache.
#
# To move it: change the commit in url, and put the new tarball's sha256 in
# ref (`just bst source track brussels.bst` does both from track).
kind: junction

sources:
- kind: tar
  url: https://github.com/tuna-os/brussels/archive/b5d0bc1fccbdcf3ac2c11021de1f1fe3beaf2aa0.tar.gz
  ref: 1cf73782dc90ab7a3a423c7fcd5edccc26fadc3315052853f67bfb3347b36b1a

config:
  options:
    arch: '%{arch}'
  overrides:
    freedesktop-sdk.bst: freedesktop-sdk.bst
    gnome-build-meta.bst: gnome-build-meta.bst
    plugins/buildstream-plugins.bst: dakota.bst:plugins/buildstream-plugins.bst
    plugins/buildstream-plugins-community.bst: dakota.bst:plugins/buildstream-plugins-community.bst
```

Use a plain `https://` URL here. A junction cannot use the source aliases
from `dakota.bst:include/aliases.yml` (`bst show` stops with "Invalid
alias").

To move the junction to a newer Brussels commit, change the commit in
`url`, and put the new tarball's sha256 in `ref`:

```sh
curl -sL https://github.com/tuna-os/brussels/archive/<commit>.tar.gz | sha256sum
```

`elements/custom/desktop.bst`:

```yaml
# The desktop: XFCE on Wayland (the xfwl4 compositor) from tuna-os/brussels,
# with GDM as the login screen.
#
# GDM draws its login screen with GNOME Shell, so the login screen keeps
# GNOME Shell, gnome-session and the settings daemon. They come from
# Dakota's cache and cost nothing to build. The integration commands below
# take the GNOME session out of the session menu and make XFCE the default.
# To drop GNOME Shell completely, use greetd instead of GDM (see
# docs/desktops.md).
kind: stack

depends:
  - brussels.bst:xfce-linux/xfce-linux-cluster.bst

  # The login screen
  - gnome-build-meta.bst:core/gdm.bst
  - gnome-build-meta.bst:core/gnome-shell.bst
  - gnome-build-meta.bst:core/gnome-session.bst
  - gnome-build-meta.bst:core/gnome-settings-daemon.bst

public:
  bst:
    integration-commands:
      # XFCE only: no GNOME session in GDM's menu
      - rm -f /usr/share/wayland-sessions/gnome*.desktop /usr/share/xsessions/gnome*.desktop
      - test -f /usr/share/wayland-sessions/xfwl4.desktop
      - mkdir -p /etc/gdm
      - printf '[daemon]\nDefaultSession=xfwl4.desktop\n' > /etc/gdm/custom.conf
```

`files/custom/usr/share/xdg-desktop-portal/portals.conf`. XFCE has no
portal backend of its own, so it uses the GTK one:

```ini
# Portals for XFCE: the GTK portal for everything.
[preferred]
default=gtk;
```

Add the desktop to `elements/custom/deps.bst`:

```yaml
depends:
  - custom/files.bst

  # The desktop that replaces GNOME
  - custom/desktop.bst
```

### 4. Check

```sh
just bst show oci/image.bst
just check-cache
```

`just check-cache` lists the 56 elements from the table above.

### The login screen

GDM draws its login screen with GNOME Shell. You have two choices:

- **Keep GDM.** This is what the example and Brussels do.
  `custom/desktop.bst` adds `core/gdm.bst`, `core/gnome-shell.bst`,
  `core/gnome-session.bst` and `core/gnome-settings-daemon.bst`. All of
  them come from the cache. GNOME Shell (and with it Mutter and Settings)
  is back on disk, but only for the login screen. The integration
  commands take the GNOME session out of the menu and make XFCE the
  default.
- **Use greetd** and leave GNOME Shell out. You build greetd and a greeter.
  [zirconium-hawaii](https://github.com/zirconium-dev/zirconium-hawaii)
  (`core/greetd.bst`, `desktop/dux-greeter.bst`) and
  [cosmic-build-meta](https://github.com/RazorfinOS-org/cosmic-build-meta)
  (`core-deps/greetd.bst`, `core/cosmic-greeter.bst`,
  `oci/integration/cosmic-greeter-config.bst`) run greetd today. Enable
  the service with a preset file, for example
  `files/custom/usr/lib/systemd/system-preset/40-greetd.preset`:

  ```
  enable greetd.service
  ```

  Brussels has `xfce-linux/greetd.bst` and `xfce-linux/regreet.bst`, but
  does not enable them yet.

### The first user

GNOME Initial Setup goes with GNOME Shell. Machines that switch from
Bluefin with `bootc switch` keep their users. A fresh install needs an
installer that creates the first user. The tuna-os images use their own
installers for this.

### When Dakota moves

`just update-dakota` moves the junction. The overrides keep working as long
as Dakota keeps these element names. If Dakota renames or removes one,
`bst show` stops with an error that names it, so you notice at once. If
Dakota adds a new GNOME-only package, run the check in step 2 again: it
shows GNOME Shell components that came back.

### If you do not want overrides in dakota.bst

You can leave `elements/dakota.bst` untouched instead. Then
`oci/layers/stack.bst` does not depend on Dakota's `bluefin-stack.bst`. It
depends on a stack of your own that lists Dakota's elements one by one,
without the GNOME desktop, and repeats Dakota's integration commands. No
Dakota element gets a new key, not even a stack. The cost is a list of
about 200 lines that you compare with Dakota's at each update. The files
are in `examples/desktops/explicit-base/` (`custom/base.bst` and
`oci/layers/stack.bst`; `custom/desktop.bst` is the same as above and goes
into the stack). With XFCE, this way built 50 elements and took 1,095 of
1,145 from the cache.

## Other desktops with the same pattern

The XFCE example works for any desktop that a BuildStream project
packages: junction the project, replace its freedesktop-sdk junction with
yours, and depend on its desktop stack in `custom/desktop.bst`. These two
were checked with `bst show` and `just check-cache`, but not built or
booted. Their files are in `examples/desktops/kde/` and
`examples/desktops/cosmic/`.

| Desktop | Junction | Elements | From the cache | Built |
| --- | --- | --- | --- | --- |
| KDE Plasma | `tuna-os/tromso` | 1,280 | 1,097 | 183: 156 KDE elements (Qt 6, Frameworks, Plasma), freedesktop-sdk's codecs-extra FFmpeg with x264 and x265 (3), and the 24 stacks and assembly elements |
| COSMIC | `RazorfinOS-org/cosmic-build-meta` | 1,151 | 1,088 | 63: 37 COSMIC elements (mostly Rust), freedesktop-sdk's NetworkManager and newt (2), and the 24 stacks and assembly elements |

#### KDE Plasma

Tromsø keeps its own copies of some gnome-build-meta elements (GLib,
GObject Introspection, NetworkManager, ModemManager, ...). Without
overrides, the image would get a second GLib and a second NetworkManager,
and you would build 23 more elements. The overrides below point Tromsø at
the elements that Dakota ships. They only change Tromsø's elements, not
Dakota's.

`elements/tromso.bst`:

```yaml
# tuna-os/tromso (KDE Plasma), as a junction. Its freedesktop-sdk junction
# and plugin junctions are replaced with this project's (Dakota's).
#
# Tromso keeps its own copies of some gnome-build-meta elements (GLib,
# NetworkManager, ...). The overrides below point them at the ones Dakota
# ships, so the image has one copy of each and they come from the cache.
kind: junction

sources:
- kind: tar
  url: https://github.com/tuna-os/tromso/archive/b5f00e90a22d820214e7e1be2eb5ea553f44f8d1.tar.gz
  ref: a7a98a3edbb15a1e19b3d61b62ff1faa73999ad1abb6ef6b303cee04c757e83d

config:
  options:
    arch: '%{arch}'
  overrides:
    freedesktop-sdk.bst: freedesktop-sdk.bst
    plugins/buildstream-plugins.bst: dakota.bst:plugins/buildstream-plugins.bst
    plugins/buildstream-plugins-community.bst: dakota.bst:plugins/buildstream-plugins-community.bst

    sdk/glib.bst: gnome-build-meta.bst:sdk/glib.bst
    sdk/gobject-introspection.bst: gnome-build-meta.bst:sdk/gobject-introspection.bst
    sdk/pygobject.bst: gnome-build-meta.bst:sdk/pygobject.bst
    sdk/libsecret.bst: gnome-build-meta.bst:sdk/libsecret.bst
    sdk/vala.bst: gnome-build-meta.bst:sdk/vala.bst
    sdk/gi-docgen.bst: gnome-build-meta.bst:sdk/gi-docgen.bst
    sdk/gtk-doc.bst: gnome-build-meta.bst:sdk/gtk-doc.bst
    sdk/sysprof-minimal.bst: gnome-build-meta.bst:sdk/sysprof-minimal.bst
    core-deps/NetworkManager.bst: gnome-build-meta.bst:core-deps/NetworkManager.bst
    core-deps/mobile-broadband-provider-info.bst: gnome-build-meta.bst:core-deps/mobile-broadband-provider-info.bst
    core-deps/hwdata.bst: gnome-build-meta.bst:core-deps/hwdata.bst
    core-deps/libdisplay-info.bst: gnome-build-meta.bst:core-deps/libdisplay-info.bst
    core-deps/xorg-lib-xmu.bst: gnome-build-meta.bst:core-deps/xorg-lib-xmu.bst
    core-deps/xauth.bst: gnome-build-meta.bst:core-deps/xauth.bst
    core-deps/xvfb.bst: gnome-build-meta.bst:core-deps/xvfb.bst
    core-deps/libmbim.bst: freedesktop-sdk.bst:components/libmbim.bst
    core-deps/libqmi.bst: freedesktop-sdk.bst:components/libqmi.bst
    core-deps/libqrtr-glib.bst: freedesktop-sdk.bst:components/libqrtr-glib.bst
    core-deps/ModemManager.bst: freedesktop-sdk.bst:components/modemmanager.bst
    core-deps/libpcap.bst: gnome-build-meta.bst:freedesktop-sdk-extra.bst:components/libpcap.bst
    core-deps/ppp.bst: gnome-build-meta.bst:freedesktop-sdk-extra.bst:components/ppp.bst
```

`elements/custom/desktop.bst` (`org.kde.plasma.desktop.bst` already has
SDDM and `xdg-desktop-portal-kde`):

```yaml
# The desktop: KDE Plasma from tuna-os/tromso, with SDDM.
kind: stack

depends:
  - tromso.bst:kde/org.kde.plasma.desktop.bst
  - tromso.bst:kde/plasma/sddm.bst
```

Still to do before this boots: enable `sddm.service` (Tromsø does it in
`tromso/system-config.bst` and `kde/config/50-plasma.preset`), and check
for files that two elements install (Tromsø's Plasma and Bluefin's
configuration).

#### COSMIC

`elements/cosmic.bst`:

```yaml
# RazorfinOS-org/cosmic-build-meta (COSMIC), as a junction. Its freedesktop-sdk
# junction and plugin junctions are replaced with this project's (Dakota's).
kind: junction

sources:
- kind: tar
  url: https://github.com/RazorfinOS-org/cosmic-build-meta/archive/32e39cd4d9f86322cf42d586d03ede0d0e75b90f.tar.gz
  ref: f1e29e8557a775afd3d17d728bf1bda1aa87ecb5b70711c1ff03fb3394cdb9ef

config:
  options:
    arch: '%{arch}'
  overrides:
    freedesktop-sdk.bst: freedesktop-sdk.bst
    plugins/buildstream-plugins.bst: dakota.bst:plugins/buildstream-plugins.bst
    plugins/buildstream-plugins-community.bst: dakota.bst:plugins/buildstream-plugins-community.bst
```

`elements/custom/desktop.bst`:

```yaml
# The desktop: COSMIC from RazorfinOS-org/cosmic-build-meta, with
# cosmic-greeter on greetd as the login screen.
kind: stack

depends:
  - cosmic.bst:core/public-stacks/cosmic-session.bst
  - cosmic.bst:core/public-stacks/cosmic-apps.bst
  - cosmic.bst:oci/integration/cosmic-greeter-config.bst
```

Still to do before this boots: enable `greetd.service` (cosmic-build-meta
uses `files/oci/systemd-presets/90-cosmic.preset`), and mask
`getty@tty1.service` as its `oci/cosmic/image.bst` does.
`cosmic-greeter-config.bst` also installs `/etc/pam.d/systemd-user`, which
can clash with Bluefin's PAM setup. COSMIC's applets use freedesktop-sdk's
NetworkManager, so the image gets it next to Dakota's (gnome-build-meta's).
An override for it in `cosmic.bst` has no effect, because that element
belongs to the shared freedesktop-sdk junction. Fixing it means patching
cosmic-build-meta's elements.

Pantheon from [Athens](https://github.com/tuna-os/athens) was not tried.
Gala, its window manager, needs Athens' own Mutter 50 build
(`desktop/mutter.bst`), and its login screen is LightDM with elementary's
greeter. Expect to build Mutter and most of Pantheon.

## Sister repositories

These repositories build a whole image with another desktop. They do not junction Dakota: they have their own freedesktop-sdk
(and some a gnome-build-meta) junction, their own kernel and their own
boot setup. Read them for complete, working element sets.

| Repository | Desktop | Login screen | Junctions | Where the desktop is |
| --- | --- | --- | --- | --- |
| [tuna-os/brussels](https://github.com/tuna-os/brussels) | XFCE on Wayland (xfwl4) | GDM | freedesktop-sdk, gnome-build-meta, at Dakota's pins | `elements/xfce-linux/`, `core/meta-xfce-core-apps.bst` |
| [tuna-os/tromso](https://github.com/tuna-os/tromso) | KDE Plasma 6 | SDDM | freedesktop-sdk; the KDE elements live in the repository (its `kde-buildstream.bst` junction is unused) | `elements/kde/`, `kde/org.kde.plasma.desktop.bst` |
| [tuna-os/athens](https://github.com/tuna-os/athens) | Pantheon (elementary) | LightDM with elementary's greeter | freedesktop-sdk, freedesktop-sdk-extra, gnome-build-meta | `elements/desktop/`, `stacks/pantheon.bst` |
| [RazorfinOS-org/cosmic-build-meta](https://github.com/RazorfinOS-org/cosmic-build-meta) | COSMIC | greetd with cosmic-greeter | freedesktop-sdk | `elements/core/`, `core/public-stacks/cosmic-session.bst` |
| [zirconium-dev/zirconium-hawaii](https://github.com/zirconium-dev/zirconium-hawaii) | niri with a Quickshell shell | greetd with dux-greeter | freedesktop-sdk, gnome-build-meta (portals, Nautilus) | `elements/desktop/`, `stacks/desktop.bst` |
| [tuna-os/ohio](https://github.com/tuna-os/ohio) | GNOME core with its own shell | GDM | freedesktop-sdk, gnome-build-meta, at Dakota's pins; overrides `core/meta-gnome-core-shell.bst` with `tuna/meta-gnome-core-shell.bst` | `elements/tuna/` |
