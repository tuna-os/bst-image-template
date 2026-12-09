# Live ISO and installer

You can make a live ISO of your image. The ISO starts a desktop session from
a USB stick. From that session, you can install your image on the computer.
The installed system then gets its updates from your image on GHCR.

The ISO is [Dakota's live ISO](https://github.com/projectbluefin/dakota/blob/main/docs/live-iso.md).
Its build script, its installer and its tools come through the
`dakota.bst` junction, as `dakota.bst:iso/tools.bst`. Bluefin's cache has
them, so you build nothing. You add no elements and no files to your
repository, only `iso.justfile` and `.github/workflows/build-iso.yml`.

## What you need

- podman, [just](https://github.com/casey/just) and skopeo.
- About 30 GB of free disk space while the ISO builds.
- To test the ISO: `qemu-system-x86_64`, the UEFI firmware (`edk2-ovmf` on
  Fedora, `ovmf` on Debian and Ubuntu) and KVM. `swtpm` is optional.
- A published image, so `ghcr.io/<owner>/<image>:latest` after the first
  run of **Build the image**. Make the package public, or log in first:

  ```sh
  skopeo login ghcr.io
  ```

## Build the ISO

1. Build the ISO of your published image:

   ```sh
   just iso
   ```

   The recipe takes the image name from `IMAGE_REF` in
   `elements/custom/os-release.bst`. `scripts/setup.sh` set it.

2. The ISO is in `.build-iso/`:

   ```
   .build-iso/<image>-live.iso            the ISO, about 5 GB
   .build-iso/<image>-live.iso-CHECKSUM   its SHA-256 sum
   .build-iso/<image>-live.json           the image ID, digest and update reference
   ```

The first run downloads about 2 GB of tools from Bluefin's cache, into
`~/.cache/buildstream`. The whole build takes about 15 minutes.

### Other images

`just iso IMAGE ORIGIN` builds the ISO of any image:

- `IMAGE` is the image to put on the ISO. Use any name that skopeo reads,
  such as `docker://ghcr.io/<owner>/<image>@sha256:...`.
- `ORIGIN` is where the installed system gets its updates, in the form
  `registry/name:tag`.

```sh
just iso docker://ghcr.io/<owner>/<image>:testing ghcr.io/<owner>/<image>:testing
```

### An image you built yourself

After `just build`, you can make an ISO of the local image:

```sh
just build
just iso-local
```

The installed system still gets its updates from
`ghcr.io/<owner>/<image>:latest`. Its first update downloads that image.

## Test the ISO

Start the ISO in QEMU without a window. The test waits until the desktop
runs, for at most ten minutes. It ends with `PASS` or `FAIL`. It needs KVM:

```sh
just iso-test
```

The serial log is in `.build-iso/serial.log`.

To try the installer, start the ISO in a QEMU window:

```sh
just boot-iso
```

The virtual machine has an empty 64 GB disk (`.build-iso/disk.qcow2`).
Install on that disk. Then close the window and run `just boot-iso` again:
the virtual machine now starts from the disk. When `swtpm` is installed, the
virtual machine has a TPM, and the installer can encrypt the disk.

On a machine without a screen, show the virtual machine over VNC (port 5900):

```sh
just iso_display=vnc=:0 boot-iso
```

To start again from an empty disk, or to delete everything:

```sh
just clean-iso
```

## Write the ISO to a USB stick

The ISO is a disk image. Write it to the whole stick, not to a partition.
This erases the stick.

```sh
lsblk                                   # find the stick, for example /dev/sdX
sudo dd if=.build-iso/<image>-live.iso of=/dev/sdX bs=4M status=progress oflag=direct
sync
```

Fedora Media Writer, GNOME Disks ("Restore Disk Image") and Ventoy also
work. Start the computer from the stick in UEFI mode.

## How the installer works

The ISO starts your image's own kernel. The live session runs your image,
with the user `live`. The installer opens with the session.

- **Try** closes the installer. "Install" in the app grid opens it again.
- **Install** erases the disk that you choose. It makes one EFI partition
  and one btrfs root. There is no dual boot and no separate `/home`.
- With a TPM 2.0, the installer encrypts the disk with LUKS by default and
  shows a recovery key at the end. Keep the key. Without a TPM, the disk is
  not encrypted.
- The installer moves the running session onto the disk. While it copies,
  you create your account.
- Then the installer downloads the Flatpaks of your image, when the computer
  is online. Otherwise the first start of the installed system downloads
  them.
- The first start of the installed system removes the live user and the
  installer.

## Updates after the install

The ISO records `ghcr.io/<owner>/<image>:latest` (the `ORIGIN`) as the image
of the installed system. Check it:

```sh
sudo bootc status
```

Bluefin's updater downloads each new image that CI pushes and applies it
at the next start. To update now:

```sh
sudo bootc upgrade
```

If your GHCR package is private, the installed system cannot download
updates. Make the package public.

## The ISO in CI

`.github/workflows/build-iso.yml` runs:

- after each successful run of **Build the image** on `main`;
- by hand: **Actions → Build the live ISO → Run workflow**.

It does these steps:

1. It finds the digest of `ghcr.io/<owner>/<image>:latest` and checks the
   keyless signature from `build.yml`.
2. It runs `just iso` on that digest. The installed system follows
   `:latest`.
3. It runs `just iso-test`. If the desktop does not start, the run fails.
4. It uploads the ISO as the artifact `<image>-live-iso`, for 14 days.
5. After **Build the image**, or by hand with **Push the ISO to GHCR**
   selected, it pushes the ISO to `ghcr.io/<owner>/<image>/live-iso:latest`
   and a date tag.

Download the ISO from GHCR with [oras](https://oras.land):

```sh
oras pull ghcr.io/<owner>/<image>/live-iso:latest
```

The new `live-iso` package is private at first, as the image was. Change its
visibility in the package settings.

### Size limits

The ISO is about 5 GB.

| Where | Limit | Fits? |
| --- | --- | --- |
| Actions artifact, public repository | no size limit; kept up to 90 days | yes |
| Actions artifact, private repository on the Free plan | 500 MB of storage for artifacts and packages | no |
| Release asset | each file under 2 GiB | no |
| GHCR | 10 GB for each layer | yes |

GitHub's free runners build it: the workflow uses one `ubuntu-24.04` job for
about 30 minutes.

## Limits

- The installer and the live session come from Bluefin. Some texts say
  "Bluefin", for example "Install Bluefin". To change them, propose a change
  to [projectbluefin/dakota](https://github.com/projectbluefin/dakota).
- x86_64 only. The ISO needs UEFI. It does not start on a BIOS-only
  computer.
- The ISO tools come from the junction. `just update-dakota` updates them
  along with Bluefin.
- The image on the ISO must be a Dakota-based image like yours: the build
  needs its kernel, initramfs, systemd-boot and bootc.

## Other ways to install your image

- **Switch a running Bluefin or other bootc system** (no ISO):

  ```sh
  sudo bootc switch ghcr.io/<owner>/<image>:latest
  ```

- **Make a disk image for a virtual machine** with
  [bcvk](https://github.com/bootc-dev/bcvk) or `bootc install to-disk`, as
  Dakota's `just generate-bootable-image` does.
