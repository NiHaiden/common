#!/usr/bin/bash
# Install Aurora's shared system files into DESTDIR for a KDE Linux image.
# Usage: install.sh DESTDIR [--dx]
# Needs bash, coreutils, findutils, gzip and python3. rsvg-convert is optional (PNG logo renders).
set -euo pipefail

usage() {
	echo "Usage: $0 DESTDIR [--dx]" >&2
	exit 2
}
[[ $# -eq 1 || $# -eq 2 ]] || usage
DESTDIR=$1
DX=0
if [[ $# -eq 2 ]]; then
	[[ $2 == --dx ]] || usage
	DX=1
fi

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
REPO=$(dirname "$HERE")
LNF=usr/share/plasma/look-and-feel
KDE_PROFILE_XDG=usr/share/kde-settings/kde-profile/default/xdg

# Assemble in a scratch tree so excludes and moves never touch files already in DESTDIR.
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT

# Fit the SVG's viewBox into a BOX_W x BOX_H box centred on a W x H canvas,
# like `magick -resize BOX_WxBOX_H -gravity center -extent WxH`.
FIT_SVG_PY='
import re, sys
src, width, height, box_w, box_h = sys.argv[1], *map(float, sys.argv[2:6])
svg = open(src, encoding="utf-8").read()
root = re.search(r"<svg\b[^>]*>", svg)
view_box = re.search(r"\sviewBox=\"([^\"]+)\"", root.group(0))
if not view_box:
    sys.exit(f"{src}: needs a viewBox to be fitted")
x, y, w, h = map(float, view_box.group(1).replace(",", " ").split())
scale = min(box_w / w, box_h / h)
vw, vh = width / scale, height / scale
tag = re.sub(r"\s(width|height|viewBox|preserveAspectRatio)=\"[^\"]*\"", "", root.group(0))
tag = tag[:4] + f" width=\"{width:g}\" height=\"{height:g}\" viewBox=\"{x - (vw - w) / 2:g} {y - (vh - h) / 2:g} {vw:g} {vh:g}\"" + tag[4:]
sys.stdout.write(svg[:root.start()] + tag + svg[root.end():])
'

# render_png SRC OUT W H [BOX_W BOX_H]: without a box the SVG is stretched to W x H (magick -resize WxH!).
render_png() {
	if [[ $# -eq 6 ]]; then
		python3 -c "$FIT_SVG_PY" "$1" "$3" "$4" "$5" "$6" | rsvg-convert -w "$3" -h "$4" -o "$2"
	else
		rsvg-convert -w "$3" -h "$4" -o "$2" "$1"
	fi
}

# 1. Logos, as the logos stage of Containerfile lays them out.
LOGOS=$REPO/logos
SCALABLE=$STAGE/usr/share/icons/hicolor/scalable
PIXMAPS=$STAGE/usr/share/pixmaps
SPINNER=$STAGE/usr/share/plymouth/themes/spinner
install -d "$SCALABLE/apps" "$SCALABLE/places" "$PIXMAPS"
install -m644 "$LOGOS/distributor-logo.svg" "$SCALABLE/"
install -m644 \
	"$LOGOS/auroralogo-white.svg" \
	"$LOGOS/distributor-logo-symbolic.svg" \
	"$LOGOS/auroralogo-circle-symbolic.svg" \
	"$LOGOS/auroralogo-pride.svg" \
	"$LOGOS/auroralogo-pride-trans.svg" \
	"$SCALABLE/places/"
install -m644 "$LOGOS/aurora-banner.svg" "$PIXMAPS/"
ln -sfr "$PIXMAPS/aurora-banner.svg" "$PIXMAPS/fedora-logo.svg"
ln -sfr "$PIXMAPS/aurora-banner.svg" "$PIXMAPS/fedora_whitelogo.svg"
ln -sfr "$SCALABLE/distributor-logo.svg" "$PIXMAPS/fedora-logo-sprite.svg"
ln -sfr "$SCALABLE/distributor-logo.svg" "$SCALABLE/places/distributor-logo.svg"
ln -sfr "$SCALABLE/distributor-logo.svg" "$SCALABLE/places/auroralogo-gradient.svg"
ln -sfr "$SCALABLE/places/distributor-logo-symbolic.svg" "$SCALABLE/places/auroralogo-symbolic.svg"
ln -sfr "$SCALABLE/places/distributor-logo-symbolic.svg" "$SCALABLE/places/distributor-logo-white.svg"
ln -sfr "$SCALABLE/places/distributor-logo-symbolic.svg" "$SCALABLE/places/start-here.svg"
ln -sfr "$SCALABLE/places/distributor-logo-symbolic.svg" "$SCALABLE/apps/start-here.svg"

if command -v rsvg-convert >/dev/null; then
	install -d "$SPINNER"
	render_png "$LOGOS/aurora-banner.svg" "$PIXMAPS/fedora-logo.png" 400 100 380 100
	render_png "$LOGOS/aurora-banner.svg" "$PIXMAPS/fedora-logo-small.png" 128 32 122 32
	render_png "$LOGOS/aurora-banner.svg" "$PIXMAPS/fedora_logo_med.png" 200 100 190 50
	render_png "$LOGOS/distributor-logo.svg" "$PIXMAPS/system-logo.png" 256 256
	render_png "$LOGOS/distributor-logo.svg" "$PIXMAPS/fedora-logo-sprite.png" 128 128
	render_png "$LOGOS/distributor-logo.svg" "$PIXMAPS/system-logo-white.png" 256 256
	render_png "$LOGOS/aurora-banner.svg" "$SPINNER/watermark.png" 128 32 122 32
	cp "$SPINNER/watermark.png" "$SPINNER/kinoite-watermark.png"
else
	echo "WARNING: rsvg-convert not found; skipping PNG renders (usr/share/pixmaps/*.png, plymouth spinner watermark)" >&2
fi

SPLASH_IMAGES=$STAGE/$LNF/dev.getaurora.aurora.desktop/contents/splash/images
install -d "$SPLASH_IMAGES"
gzip -n -c "$LOGOS/distributor-logo.svg" >"$SPLASH_IMAGES/aurora_logo.svgz"

# 2. Upstream system files minus kde-linux/exclude.txt.
UPSTREAM=$STAGE/upstream
mkdir "$UPSTREAM"
cp -a "$REPO/system_files/shared/." "$UPSTREAM/"
if ((DX)); then
	cp -a "$REPO/system_files/dx/." "$UPSTREAM/"
fi
while read -r line; do
	path=${line%%#*}
	path=${path//[[:space:]]/}
	[[ -n $path ]] || continue
	if [[ $path == /* || $path == *..* ]]; then
		echo "exclude.txt: path must be relative and must not contain '..': $path" >&2
		exit 1
	fi
	rm -rf "${UPSTREAM:?}/$path"
done <"$HERE/exclude.txt"
cp -a "$UPSTREAM/." "$STAGE/"
rm -rf "$UPSTREAM"

# 3. Branding submodule.
if [[ -d $REPO/branding/system_files ]]; then
	cp -a "$REPO/branding/system_files/." "$STAGE/"
else
	echo "WARNING: branding submodule not checked out; skipping branding/system_files" >&2
fi

# 4. KDE Linux overlays.
cp -a "$HERE/system_files/shared/." "$STAGE/"
if ((DX)); then
	cp -a "$HERE/system_files/dx/." "$STAGE/"
fi

# 5. Share the dark look-and-feel's scripts, splash and layouts with the light variant (themes can't use each other's files).
for dir in plasmoidsetupscripts splash layouts; do
	cp -r "$STAGE/$LNF/dev.getaurora.aurora.desktop/contents/$dir" "$STAGE/$LNF/dev.getaurora.auroralight.desktop/contents/"
done

# 6. KDE Linux has no kde-profile XDG dir in XDG_CONFIG_DIRS; Plasma defaults go to /etc/xdg (etc-factory merges them).
if [[ -d $STAGE/$KDE_PROFILE_XDG ]]; then
	install -d "$STAGE/etc/xdg"
	cp -a "$STAGE/$KDE_PROFILE_XDG/." "$STAGE/etc/xdg/"
	rm -rf "$STAGE/usr/share/kde-settings"
fi

mkdir -p "$DESTDIR"
cp -a "$STAGE/." "$DESTDIR/"
