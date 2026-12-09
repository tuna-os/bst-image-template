# BuildStream image template

Build your own bootc image on top of
[Bluefin (Dakota)](https://github.com/projectbluefin/dakota) with
[BuildStream](https://buildstream.build), on free GitHub runners.

Your repository only holds what you add. Bluefin itself comes in through one
junction, [`elements/dakota.bst`](elements/dakota.bst), pinned to a Dakota
commit that Dakota's CI already built. That means almost all of the image
(about 1,190 of 1,210 elements) downloads from Bluefin's public cache instead
of building.

The CI comes from [tuna-os/bst-ci](https://github.com/tuna-os/bst-ci), the
same pipeline used by [Ohio](https://github.com/tuna-os/ohio),
[Brussels](https://github.com/tuna-os/brussels),
[Tromsø](https://github.com/tuna-os/tromso) and
[Athens](https://github.com/tuna-os/athens).

## Quick start

1. Click **Use this template** and create your repository.
2. Clone it and run the setup script. It reads your owner and repo name from
   the git remote:

   ```sh
   scripts/setup.sh            # or: scripts/setup.sh <owner> <image> "Title"
   git diff                    # check the changes
   git commit -am "Set up my image" && git push
   ```

3. On GitHub, open **Settings → Actions → General → Workflow permissions** and
   pick **Read and write permissions**. CI needs this to push to GHCR.
4. The push starts the **Build the image** workflow. When it's done, your
   image is at `ghcr.io/<owner>/<image>:latest`. Switch a bootc machine to it:

   ```sh
   sudo bootc switch ghcr.io/<owner>/<image>:latest
   ```

   GHCR makes new packages private. To make yours public, change its
   visibility in the package settings.

## Repository layout

```
elements/
  dakota.bst              Bluefin, pinned to a Dakota commit with a green build
  custom/deps.bst         the list of things you add to the image
  custom/files.bst        copies files/custom/ into the image
  custom/os-release.bst   your image's name, URLs and update reference
  custom/fastfetch.bst    example: a program built from source
  custom/signing.bst      optional: installed systems check your cosign key
  oci/                    image assembly, adapted from Dakota (leave it alone)
files/custom/             files for the image root (/usr, /etc)
examples/desktops/        other desktops, ready to copy
docs/                     guides
```

## Adding things

Everything you add goes into
[`elements/custom/deps.bst`](elements/custom/deps.bst).

- **A package Dakota, GNOME or freedesktop-sdk already has.** Add its element
  name, e.g. `freedesktop-sdk.bst:components/nano.bst`. It's almost always
  cached, so there's nothing to build.
- **Files** (config, systemd units, dconf defaults, scripts). Put them under
  `files/custom/` at the path they should have in the image, e.g.
  `files/custom/etc/dconf/db/distro.d/50-my-defaults`.
- **A program built from source.** Copy
  [`custom/fastfetch.bst`](elements/custom/fastfetch.bst), change the URL,
  then fill in the ref:

  ```sh
  just bst source track custom/<name>.bst
  ```

  `meson`, `cmake`, `autotools`, `make` and `pyproject` work out of the box.
  For any other element kind, add it under `plugins:` in `project.conf`
  first.

When you open a pull request, CI lints your elements and comments with a list
of what isn't cached (and so will be built) and how long that should take.

## Guides

- [Other desktops](docs/desktops.md): add a session next to GNOME (niri), or
  replace GNOME (XFCE, KDE Plasma, COSMIC).
- [Signing](docs/signing.md): images are signed keyless already. Add your own
  key so installed systems refuse unsigned updates.
- [Live ISO and installer](docs/iso.md): `just iso` builds a bootable ISO that
  installs your image.

## Building locally

You need podman and [just](https://github.com/casey/just). The export step
uses sudo, because bootc expects the image in the rootful podman store.

```sh
just check-cache       # list what you'd build; everything else downloads
just build             # build and load localhost/<image>:latest
just chunkify          # optional: one layer per component, for smaller updates
just lint              # bootc container lint
```

The first build downloads about 28 GB. Have about 80 GB free.

## Staying up to date

- **Update Dakota** runs weekly. It opens a pull request that moves
  `elements/dakota.bst` to Dakota's newest green commit. Merge it to rebuild
  on the new Bluefin. To do the same by hand: `just update-dakota`.
- **Build the image** also runs daily, so you pick up security fixes.
- Don't run `bst source track dakota.bst`. It can land on a commit Dakota's
  CI hasn't built yet, and then you'd build all of Bluefin yourself.

## Keeping the cache working

Dakota's elements only come from the cache while their cache keys match
Dakota's own build. These things break that:

- **Changing an option from Dakota's default** (`gaming`, `x86_64_v3`, ...)
  changes the keys of almost everything. You'd build Bluefin yourself, which
  takes hours.
- **Your own junction or patches for gnome-build-meta or freedesktop-sdk.**
  Same result.
- **An override in `elements/dakota.bst`** changes the keys of the replaced
  element and everything that depends on it. Near the top of the tree (where
  only stacks depend on it) that costs minutes.

The template ships one override: `custom/os-release.bst` replaces Bluefin's
os-release, because Bluefin's update tools read the image reference from it.
That rebuilds the initramfs assembly, the boot layer and the stacks, which
takes minutes and compiles nothing.

Elements you add on top never change Dakota's keys. If you need a change in
Bluefin itself, send it to
[projectbluefin/dakota](https://github.com/projectbluefin/dakota).

## CI workflows

| Workflow | Runs on | Does |
| --- | --- | --- |
| `build.yml` | push to main, daily, manual | build, export, chunkify, push to GHCR, sign |
| `pull-request.yml` | pull requests | lint `.bst` files, comment with a build estimate |
| `update-dakota.yml` | weekly, manual | pull request that moves the Dakota junction |
| `build-iso.yml` | after a build on main, manual | live ISO, QEMU boot test, push to `ghcr.io/<owner>/<image>/live-iso` |

`build.yml` only builds elements that no public cache has. It spreads them
over parallel jobs and stores their caches in your GHCR as
`ghcr.io/<owner>/<image>/cache-image-*`. If nothing changed, no build jobs
run. Details are in [tuna-os/bst-ci](https://github.com/tuna-os/bst-ci).

## License

MIT, same as Dakota (see LICENSE). The files in `elements/oci/` are adapted
from [projectbluefin/dakota](https://github.com/projectbluefin/dakota).
