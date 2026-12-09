# BuildStream image template

Make your own bootc desktop image on top of
[Bluefin (Dakota)](https://github.com/projectbluefin/dakota), built with
[BuildStream](https://buildstream.build) on free GitHub runners.

The tuna-os images ([Ohio](https://github.com/tuna-os/ohio),
[Brussels](https://github.com/tuna-os/brussels),
[Tromsø](https://github.com/tuna-os/tromso),
[Athens](https://github.com/tuna-os/athens)) and their shared CI,
[tuna-os/bst-ci](https://github.com/tuna-os/bst-ci), use this method.

## How it works

Your repository holds only what you add. All of Bluefin comes in through one
junction, [`elements/dakota.bst`](elements/dakota.bst). This junction points at
a Dakota commit whose CI build passed, so Dakota's elements keep Dakota's
cache keys. They download from Bluefin's public cache instead of building:
about 1,190 of the 1,210 elements in the image.

```
elements/
  dakota.bst              Bluefin: the junction, at a green Dakota commit
  custom/deps.bst         your additions: one line per package
  custom/files.bst        files/custom/ copied into the image as-is
  custom/os-release.bst   your image's name, URLs and update reference
  custom/fastfetch.bst    an example of a package built from source
  custom/signing.bst      opt-in: installed systems check your cosign key
  oci/                    image assembly, adapted from Dakota's (leave as is)
files/custom/             files for the image root (/usr, /etc)
examples/desktops/        other desktops, ready to copy (docs/desktops.md)
docs/                     guides: desktops, signing, live ISO
```

## Start

1. Click **Use this template** on GitHub and create your repository.
2. Clone it and run the setup script once. It takes the names from your git
   remote:

   ```sh
   scripts/setup.sh            # or: scripts/setup.sh <owner> <image> "Title"
   git diff                    # names, labels and os-release
   git commit -am "Set up my image" && git push
   ```

3. On GitHub, go to **Settings → Actions → General → Workflow permissions**.
   Select **Read and write permissions**. CI needs it to push the image and
   its build caches to GHCR.

4. The push starts **Build the image**. When it finishes, the image is at
   `ghcr.io/<owner>/<image>:latest` and has a keyless cosign signature.
   Switch a Bluefin or other bootc machine to it, or install it on a new
   machine from the [live ISO](docs/iso.md):

   ```sh
   sudo bootc switch ghcr.io/<owner>/<image>:latest
   ```

   The first push to GHCR makes the package private. To make it public, open
   the package settings on GitHub and change its visibility.

## Guides

- [Other desktops](docs/desktops.md): add a session next to GNOME (niri), or
  replace GNOME (XFCE, KDE Plasma, COSMIC). Ready-to-copy elements are in
  `examples/desktops/`.
- [Sign the image with cosign](docs/signing.md): keyless signatures are on
  already; add your own key so installed systems check it before they update.
- [Live ISO and installer](docs/iso.md): `just iso` makes a bootable ISO with
  Bluefin's installer that installs your image.

## Add things

Edit [`elements/custom/deps.bst`](elements/custom/deps.bst):

- **A package that Dakota, GNOME or freedesktop-sdk has.** Add its element
  name, for example `freedesktop-sdk.bst:components/nano.bst`. The cache
  usually has it already, so it costs nothing to build.
- **Files** (configuration, systemd units, dconf defaults, scripts). Put them
  under `files/custom/` at their path in the image, e.g.
  `files/custom/etc/dconf/db/distro.d/50-my-defaults`.
- **A program built from source.** Copy
  [`custom/fastfetch.bst`](elements/custom/fastfetch.bst), change the URL,
  and fill in the ref:

  ```sh
  just bst source track custom/<name>.bst
  ```

  The plugins for `meson`, `cmake`, `autotools`, `make` and `pyproject` are
  ready to use. Before you add an element of another kind, add the kind to
  `plugins:` in `project.conf`.

Open a pull request. **Check a pull request** lints the elements and posts an
estimate: which elements are not cached, so CI builds them, and how long that
takes.

## Build on your own machine

You need podman and [just](https://github.com/casey/just). The export uses
sudo, because it writes to the rootful podman store, as bootc expects.

```sh
just check-cache       # what you would build; the rest downloads
just build             # build oci/image.bst and load localhost/<image>:latest
just chunkify          # optional: one layer per component, for small updates
just lint              # bootc container lint
```

The first build downloads about 28 GB from the caches. Keep about 80 GB free.

## Stay up to date

- **Update Dakota** runs each week. It moves `elements/dakota.bst` to Dakota's
  newest commit with a green build, and opens a pull request. Merge the pull
  request to rebuild on the new Bluefin. You can also run
  `just update-dakota` on your machine.
- **Build the image** also runs each day, so you get the security fixes
  that come with each Dakota update.
- Do not track the junction with `bst source track dakota.bst`. A commit that
  Dakota's CI has not built yet has no cache, and you would build all of
  Bluefin yourself (hours on free runners).

## Keep the cache working

Dakota's elements come from the cache only while their cache keys stay the
same as in Dakota's own build.

- **An option value other than Dakota's default** (`gaming`, `x86_64_v3`,
  ...) re-keys almost all of Dakota, and you build Bluefin yourself (hours).
- **A junction or patch of your own for gnome-build-meta or
  freedesktop-sdk** does the same.
- **An override in `elements/dakota.bst`** re-keys only the element it
  replaces and the elements that depend on it. Override elements near the
  top, where only stacks depend on them, and the cost is minutes.

The template already has one override: `custom/os-release.bst` replaces
Bluefin's os-release, because Bluefin's update tools read the image reference
from it. That override rebuilds only the initramfs assembly, the boot layer and
the stacks. They take minutes, with no compiling.

Elements that you add on top never change Dakota's keys. If you need a
change in Bluefin itself, propose it to
[projectbluefin/dakota](https://github.com/projectbluefin/dakota).

## CI

| Workflow | When | What |
| --- | --- | --- |
| `build.yml` | push to main, daily, manual | bst-ci's multi-runner build, export, chunkify, push to GHCR, keyless signature |
| `pull-request.yml` | pull request | `.bst` lint and a build estimate comment |
| `update-dakota.yml` | weekly, manual | a pull request that moves the Dakota junction |
| `build-iso.yml` | after each image build on main, manual | live ISO, boot test in QEMU, ISO pushed to `ghcr.io/<owner>/<image>/live-iso` |

`build.yml` builds only the elements that no public cache has. It splits
them across parallel jobs and stores their caches on your GHCR, as
`ghcr.io/<owner>/<image>/cache-image-*`. A run in which nothing changed
starts no build jobs. For the details, see
[tuna-os/bst-ci](https://github.com/tuna-os/bst-ci).

## License

MIT, as Dakota (see LICENSE). The files under `elements/oci/` are adapted from
[projectbluefin/dakota](https://github.com/projectbluefin/dakota).
