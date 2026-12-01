#!/usr/bin/env sh
# KEEP THIS SMALL
# This will run on every shell that a user starts up.
export MOTD_IMAGE_NAME="$(. /usr/lib/os-release && echo "${IMAGE_ID:-$ID}")"
export MOTD_IMAGE_TAG="$(. /usr/lib/os-release && echo "${IMAGE_VERSION:-$VERSION_ID}")"
export MOTD_TIP="${MOTD_TIP:-"$(/usr/bin/cat "${MOTD_TIP_DIRECTORY:-/usr/share/ublue-os/motd/tips}"/*.md 2>/dev/null | shuf -n 1)"}"
