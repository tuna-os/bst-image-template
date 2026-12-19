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

A workflow job should build or download the ISO, run the script, upload
`e2e-out/` with `actions/upload-artifact`, and post the PNGs in a pull
request comment. The workflow file is not part of this change: add it as
`.github/workflows/e2e.yml`, triggered by `pull_request`, with
`pull-requests: write` for the comment.
