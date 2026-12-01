#!/usr/bin/bash
# KDE Linux has no image-info.json; the image name and version come from os-release.

# shellcheck source=/dev/null
. /usr/lib/os-release
echo -n "${IMAGE_ID:-$ID}:${IMAGE_VERSION:-$VERSION_ID}"
