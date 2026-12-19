# End-to-end screenshots

`scripts/e2e-screenshots.sh` boots a disk image or the live ISO in QEMU and
saves screenshots (`step-01.png`, …) plus the serial log. It fails when the
VM stops early, so a CI job that runs it proves the image boots.

```sh
just iso-local                      # or download the ISO
just e2e-screenshots .build-iso/out.iso e2e-out
```

Set `QEMU_ARGS="-enable-kvm -cpu host"` where KVM exists, and
`BOOT_WAIT`/`QEMU_MEMORY` to suit the image. Run
`tests/e2e-screenshots.test.sh` to test the script itself (it uses a fake
QEMU).

## In a pull request

`scripts/e2e-comment.sh OUTDIR BASE_URL` writes the comment body: one image
per screenshot, under a hidden `<!-- e2e-screenshots -->` marker so the job
can find and update its comment. `BASE_URL` is wherever the job published the
PNGs (a PNG in an artifact has no public URL; use a branch, a release or a
Pages site). `tests/e2e-comment.test.sh` tests it.

`.github/workflows/e2e.yml` runs on every pull request with a read-only
token and no secrets: it downloads `live-iso:latest` (pushed by
`build-iso.yml` from main; the package must be public), boots it, uploads
`e2e-out/` as the `e2e-out` artifact and lists the files in the job summary.
It cannot post a comment or publish images, because that needs write
permission. To post the screenshots in the PR, a separately authorised job can
download the artifact and run `scripts/e2e-comment.sh`. The job tests the ISO
from main, not one built from the pull request, and fails until
`build-iso.yml` has pushed one.
