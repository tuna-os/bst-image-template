# projectbluefin/dakota (Bluefin), the base of this image. Everything in the
# image that is not in elements/custom/ comes from here.
#
# Keep this on a commit of Dakota whose CI build succeeded: then Dakota's
# elements have the cache keys that Dakota's CI built, and they come from
# cache.projectbluefin.io. `just update-dakota` (and the weekly
# update-dakota.yml workflow) moves it to the newest such commit.
#
# Keep config: as it is. Another option value or override gives Dakota's
# elements other cache keys, and you build them yourself (see docs/reference.md).
kind: junction

sources:
- kind: tar
  url: https://github.com/projectbluefin/dakota/archive/3c0207af82a4148856ac75389bb4e80fdc5393e2.tar.gz
  ref: 2e0a998caef4771c793451aa56add021591725a36f56f04278ba0dab0deda31b

config:
  options:
    arch: '%{arch}'
  overrides:
    # Your os-release and image-info.json in place of Bluefin's. Only the
    # elements that stage it rebuild: the stacks and the image assembly.
    oci/os-release.bst: custom/os-release.bst
