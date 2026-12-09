# Sign your image with cosign

CI signs every image that it pushes. There are two kinds of signature:

| Signature | Set up | Who checks it |
| --- | --- | --- |
| Keyless (Sigstore) | Nothing: always on | Anyone, with `cosign verify` |
| Your own key | Steps below | Installed systems, before each update |

The keyless signature shows that your repository's `build.yml` built the
image. But a system checks a signature before an update only if its
`/etc/containers/policy.json` tells it to. Keyless policies on bootc systems
are not yet practical, so use your own key for that.

## Check the keyless signature

```sh
cosign verify ghcr.io/<owner>/<image>:latest \
  --certificate-identity-regexp '^https://github.com/<owner>/<image>/.github/workflows/build.yml@' \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com
```

## Sign with your own key

### 1. Make a key pair

Do this on your own machine, in your copy of the template. Choose a strong
password and keep it in a password manager.

```sh
cd files/signing
cosign generate-key-pair      # writes cosign.key (private) and cosign.pub
```

**Never commit `cosign.key`.** The template's `.gitignore` already ignores
it. Keep a backup of `cosign.key` and its password outside the repository.
If you lose them, CI cannot sign new images, and installed systems refuse
every update until you ship a new key (see "Change the key" below).

### 2. Give CI the private key

```sh
gh secret set COSIGN_PRIVATE_KEY < cosign.key
gh secret set COSIGN_PASSWORD      # type the password
```

### 3. Commit the public key and turn on the check

```sh
git add files/signing/cosign.pub
```

In `elements/custom/deps.bst`, add the line:

```yaml
  - custom/signing.bst
```

`custom/signing.bst` puts three files in the image:

| Path | What |
| --- | --- |
| `/usr/lib/pki/containers/<image>.pub` | your public key |
| `/etc/containers/registries.d/<image>.yaml` | reads signatures from GHCR, as `sha256-<digest>.sig` tags |
| `/etc/containers/policy.json` | Bluefin's policy, plus a rule: images from `ghcr.io/<owner>/<image>` need your signature |

The policy keeps Bluefin's other rules. `scripts/setup.sh` already wrote your
repository name into the element.

### 4. Tell the update tools to check

In `elements/custom/os-release.bst`, change `IMAGE_REF` from
`ostree-unverified-registry:` to `ostree-image-signed:`:

```yaml
  IMAGE_REF: "ostree-image-signed:docker://ghcr.io/<owner>/<image>"
```

### 5. Push

```sh
git commit -am "Sign the image with our cosign key"
git push
```

When the build finishes, the run summary of **Build the image** shows
the step **Sign the image (your key)**. That step signs the image. Then it
verifies the signature with `files/signing/cosign.pub`, so a wrong key fails
the run.

Check it yourself:

```sh
cosign verify --key files/signing/cosign.pub ghcr.io/<owner>/<image>:latest
```

## Switch a system to the signed image

On the system:

```sh
sudo bootc switch --enforce-container-sigpolicy ghcr.io/<owner>/<image>:latest
sudo systemctl reboot
```

After the reboot, the system has your policy. From then on, `bootc upgrade`
installs an image only if your key signed it. An unsigned or foreign image in
your repository fails with:

```
Source image rejected: A signature was required, but no signature exists
```

A system that switched before the image had `custom/signing.bst` gets the
policy with its next update. Check it:

```sh
cat /etc/containers/registries.d/<image>.yaml
jq '.transports.docker["ghcr.io/<owner>/<image>"]' /etc/containers/policy.json
```

## Change the key

A system checks an update with the policy of the image that it runs now.
So change the key in two builds:

1. Make the new pair. Replace `files/signing/cosign.pub` with the new public
   key, but keep the **old** private key in the secrets. Push. Systems check
   this build with the old key, accept it, and get the new policy.
2. Wait until your systems have updated and rebooted. Then set
   `COSIGN_PRIVATE_KEY` and `COSIGN_PASSWORD` to the new key, and push again.

Step 1 fails CI's own check, because the pushed signature does not match
the new `cosign.pub`. For that one build, let the step fail, or
temporarily remove the `cosign verify --key` line in `build.yml`.

## How it was tested

- The element was built with a test key. Its `policy.json` keeps Bluefin's
  scopes (`ghcr.io/ublue-os`, `quay.io/toolbx-images`) and adds the image's
  own scope.
- The same `cosign sign` command as CI signed an image in a local registry.
  `skopeo copy` was run with that policy and `registries.d` file. It accepted
  the signed image and rejected an unsigned image in the same repository.
