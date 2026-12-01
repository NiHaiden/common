#!/usr/bin/bash
# Self-check for install.sh: installs the shared and dx trees into temp dirs and checks the result.
# Usage: test.sh
set -euo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
REPO=$(dirname "$HERE")
LNF=usr/share/plasma/look-and-feel
FAILED=0
fail() {
	echo "FAIL: $*" >&2
	FAILED=1
}

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

mapfile -t EXCLUDES < <(sed -e 's/#.*//' -e 's/[[:space:]]//g' -e '/^$/d' "$HERE/exclude.txt")

# Stale excludes (upstream renamed or removed a file) and exclude/overlay clashes.
for path in "${EXCLUDES[@]}"; do
	[[ -e $REPO/system_files/shared/$path || -e $REPO/system_files/dx/$path ]] ||
		fail "exclude.txt: $path does not exist in system_files/shared or system_files/dx"
	[[ ! -e $HERE/system_files/shared/$path && ! -e $HERE/system_files/dx/$path ]] ||
		fail "exclude.txt: $path is also provided by kde-linux/system_files"
done

KEY_FILES=(
	usr/bin/ujust
	usr/bin/ublue-image-info.sh
	usr/bin/ublue-motd
	usr/share/ublue-os/just/00-entry.just
	usr/share/ublue-os/just/apps.just
	usr/share/ublue-os/just/default.just
	usr/share/ublue-os/just/shared.just
	usr/share/ublue-os/just/system.just
	usr/share/ublue-os/just/update.just
	usr/share/ublue-os/motd/env.sh
	usr/share/ublue-os/motd/tips/10-tips.md
	usr/share/ublue-os/system-setup.hooks.d/10-framework.sh
	usr/share/ublue-os/system-setup.hooks.d/99-flatpaks.sh
	usr/lib/systemd/system/ublue-system-setup.service
	usr/lib/systemd/system-preset/89-aurora.preset
	usr/lib/systemd/user-preset/89-aurora.preset
	usr/lib/udev/rules.d/70-u2f.rules
	usr/share/bash-completion/completions/ujust
	usr/share/backgrounds/aurora/aurora.xml
	etc/xdg/kcm-about-distrorc
	etc/xdg/kdeglobals
	usr/share/icons/hicolor/scalable/distributor-logo.svg
	usr/share/icons/hicolor/scalable/places/start-here.svg
	usr/share/icons/hicolor/scalable/apps/start-here.svg
	usr/share/pixmaps/aurora-banner.svg
	usr/share/pixmaps/fedora-logo-sprite.svg
	etc/xdg/fastfetch/config.jsonc
	usr/share/ublue-os/fish/themes/Aurora.theme
	usr/share/fish/vendor_conf.d/aurora-theme.fish
)
for theme in dev.getaurora.aurora.desktop dev.getaurora.auroralight.desktop; do
	KEY_FILES+=(
		"$LNF/$theme/metadata.json"
		"$LNF/$theme/contents/splash/Splash.qml"
		"$LNF/$theme/contents/splash/images/aurora_logo.svgz"
		"$LNF/$theme/contents/splash/images/busywidget.svgz"
		"$LNF/$theme/contents/splash/images/kde.svgz"
		"$LNF/$theme/contents/splash/images/plasma.svgz"
		"$LNF/$theme/contents/layouts/org.kde.plasma.desktop-layout.js"
		"$LNF/$theme/contents/plasmoidsetupscripts/org.kde.plasma.kickoff.js"
	)
done
if [[ -d $REPO/branding/system_files ]]; then
	KEY_FILES+=(usr/share/plasma/avatars/tina.png "$LNF/dev.getaurora.aurora.desktop/contents/previews/preview.png")
else
	echo "NOTE: branding submodule not checked out; not checking branding files" >&2
fi
# PNG renders and their expected sizes.
declare -A PNG_SIZES=(
	[usr/share/pixmaps/fedora-logo.png]=400x100
	[usr/share/pixmaps/fedora-logo-small.png]=128x32
	[usr/share/pixmaps/fedora_logo_med.png]=200x100
	[usr/share/pixmaps/system-logo.png]=256x256
	[usr/share/pixmaps/fedora-logo-sprite.png]=128x128
	[usr/share/pixmaps/system-logo-white.png]=256x256
	[usr/share/plymouth/themes/spinner/watermark.png]=128x32
	[usr/share/plymouth/themes/spinner/kinoite-watermark.png]=128x32
)

# Bash-check the bodies of shebang recipes; just interpolations become a placeholder word.
CHECK_JUST_PY='
import json, subprocess, sys
dump = json.loads(sys.stdin.read())
failed = 0
for name, recipe in dump["recipes"].items():
    lines = ["".join(f if isinstance(f, str) else "X" for f in line) for line in recipe["body"]]
    if not lines or not lines[0].startswith("#!") or "bash" not in lines[0]:
        continue
    result = subprocess.run(["bash", "-n"], input="\n".join(lines[1:]) + "\n", text=True, capture_output=True)
    if result.returncode:
        print(f"recipe {name}: {result.stderr.strip()}")
        failed = 1
sys.exit(failed)
'

check_tree() {
	local dest=$1 flavor=$2 path file
	for path in "${KEY_FILES[@]}"; do
		[[ -e $dest/$path ]] || fail "$flavor: missing $path"
	done
	for path in "${EXCLUDES[@]}"; do
		[[ ! -e $dest/$path ]] || fail "$flavor: excluded $path was installed"
	done
	[[ ! -e $dest/usr/share/kde-settings ]] || fail "$flavor: usr/share/kde-settings should have moved to etc/xdg"
	python3 -c 'import json, sys; json.load(open(sys.argv[1]))' "$dest/usr/share/ublue-os/fastfetch.jsonc" ||
		fail "$flavor: usr/share/ublue-os/fastfetch.jsonc is not valid JSON"
	while IFS= read -r file; do
		fail "$flavor: dangling symlink ${file#"$dest"/}"
	done < <(find "$dest" -xtype l)
	while IFS= read -r file; do
		fail "$flavor: ${file#"$dest"/} references rpm-ostree/dnf/bootc/uupd/pkexec"
	done < <(grep -rIlwE 'rpm-ostreed?|dnf|bootc|uupd|pkexec' "$dest" || true)
	while IFS= read -r file; do
		if [[ $file == *.sh ]] || head -n1 "$file" | grep -qE '^#!.*\b(ba)?sh\b'; then
			bash -n "$file" || fail "$flavor: bash -n ${file#"$dest"/}"
		fi
	done < <(find "$dest" -type f)

	if command -v rsvg-convert >/dev/null; then
		for path in "${!PNG_SIZES[@]}"; do
			size=$(python3 -c 'import struct, sys; d = open(sys.argv[1], "rb").read(24); assert d[:8] == b"\x89PNG\r\n\x1a\n"; print("%dx%d" % struct.unpack(">II", d[16:24]))' "$dest/$path" 2>/dev/null) ||
				size=missing
			[[ $size == "${PNG_SIZES[$path]}" ]] || fail "$flavor: $path is $size, expected ${PNG_SIZES[$path]}"
		done
	else
		echo "NOTE: rsvg-convert not found; not checking PNG renders" >&2
	fi

	if command -v just >/dev/null; then
		# The justfiles import each other by absolute path, so point those at the installed tree.
		mkdir -p "$WORK/just-$flavor"
		for file in "$dest"/usr/share/ublue-os/just/*.just; do
			sed "s|/usr/share/ublue-os/just/|$WORK/just-$flavor/|g" "$file" >"$WORK/just-$flavor/${file##*/}"
		done
		if just --justfile "$WORK/just-$flavor/00-entry.just" --dump --dump-format json >"$WORK/just-$flavor.json"; then
			python3 -c "$CHECK_JUST_PY" <"$WORK/just-$flavor.json" || fail "$flavor: ujust recipes fail bash -n"
		else
			fail "$flavor: ujust justfiles do not parse"
		fi
	else
		echo "NOTE: just not found; not parsing the ujust justfiles" >&2
	fi
}

# Aurora.theme: comments, [light]/[dark]/[unknown] sections and `fish_*color_* [value...]` lines with hex colors
# and set_color flags. Every section sets the same variables, so switching sections leaves no stale color.
check_fish_theme() {
	local dest=$1 theme=$1/usr/share/ublue-os/fish/themes/Aurora.theme line name value tok section=
	declare -A names=()
	while IFS= read -r line; do
		[[ -z $line || $line == \#* ]] && continue
		if [[ $line =~ ^\[(light|dark|unknown)\]$ ]]; then
			section=${BASH_REMATCH[1]}
			continue
		fi
		read -r name value <<<"$line"
		[[ -n $section && $name =~ ^fish_(pager_)?color_[a-z_]+$ ]] || fail "Aurora.theme: unexpected line: $line"
		for tok in $value; do
			[[ $tok =~ ^(--background=)?[0-9a-f]{6}$ || $tok =~ ^--(bold|italics|underline|reverse)$ ]] ||
				fail "Aurora.theme: invalid color '$tok' in: $line"
		done
		names[$section]+="$name "
	done <"$theme"
	[[ ${#names[@]} -eq 3 && ${names[light]} == "${names[dark]}" && ${names[unknown]} == "${names[dark]}" ]] ||
		fail "Aurora.theme: [light], [dark] and [unknown] must set the same variables"

	if ! command -v fish >/dev/null; then
		echo "NOTE: fish not found; not loading Aurora.theme in fish" >&2
		return
	fi
	# fish reads vendor_conf.d from XDG_DATA_DIRS; aurora-theme.fish finds the theme relative to itself.
	local home=$WORK/fish-home out
	mkdir -p "$home/.config/fish/conf.d"
	fish_in_tree() {
		env -i HOME="$home" XDG_CONFIG_HOME="$home/.config" XDG_DATA_HOME="$home/.local/share" \
			XDG_DATA_DIRS="$dest/usr/share" PATH=/usr/bin:/bin TERM=dumb fish "$@" </dev/null 2>&1
	}
	out=$(fish_in_tree -c 'fish_config theme list')
	grep -qx Aurora <<<"$out" || fail "fish: fish_config theme list does not list Aurora: $out"
	for section in light dark; do
		out=$(fish_in_tree -c "fish_config theme choose Aurora --color-theme=$section; and echo \$fish_color_command")
		[[ $out =~ ^[0-9a-f]{6}\ --theme=Aurora$ ]] || fail "fish: theme choose Aurora --color-theme=$section: $out"
	done
	# Default for interactive shells, without and with fish's private __fish_theme_paths hook.
	out=$(fish_in_tree -i -c 'echo $fish_color_command')
	[[ $out =~ ^[0-9a-f]{6}\ --theme=Aurora$ ]] || fail "fish: Aurora is not the default theme: $out"
	echo 'functions -e __fish_theme_paths' >"$home/.config/fish/conf.d/00-no-theme-hook.fish"
	out=$(fish_in_tree -i -c 'echo $fish_color_command')
	[[ $out =~ ^[0-9a-f]{6}\ --theme=Aurora$ ]] || fail "fish: Aurora is not the default theme without the hook: $out"
	rm "$home/.config/fish/conf.d/00-no-theme-hook.fish"
	# User colors win: a frozen theme (fish_config web UI) and universal variables.
	echo 'set --global fish_color_command 00ff00' >"$home/.config/fish/conf.d/fish_frozen_theme.fish"
	out=$(fish_in_tree -i -c 'echo $fish_color_command')
	[[ $out == 00ff00 ]] || fail "fish: Aurora overrode fish_frozen_theme.fish: $out"
	rm "$home/.config/fish/conf.d/fish_frozen_theme.fish"
	fish_in_tree -c 'set -U fish_color_command red' >/dev/null
	out=$(fish_in_tree -i -c 'echo $fish_color_command')
	[[ $out == red ]] || fail "fish: Aurora overrode a universal fish_color_command: $out"

	while IFS= read -r file; do
		fish -n "$file" || fail "fish -n ${file#"$dest"/}"
	done < <(find "$dest" -type f -name '*.fish')
}

bash "$HERE/install.sh" "$WORK/shared"
check_tree "$WORK/shared" shared
check_fish_theme "$WORK/shared"
[[ ! -e $WORK/shared/usr/libexec/aurora-dx-user-vscode ]] || fail "shared: dx file installed without --dx"

bash "$HERE/install.sh" "$WORK/dx" --dx
KEY_FILES+=(usr/libexec/aurora-dx-user-vscode usr/lib/systemd/system-preset/89-aurora-dx.preset usr/lib/systemd/user-preset/89-aurora-dx.preset)
check_tree "$WORK/dx" dx

# Excludes and moves happen in a scratch tree, never in DESTDIR.
mkdir -p "$WORK/existing/etc/zsh"
echo keep >"$WORK/existing/etc/zsh/zshrc"
bash "$HERE/install.sh" "$WORK/existing"
[[ $(cat "$WORK/existing/etc/zsh/zshrc") == keep ]] || fail "install.sh changed a file that already existed in DESTDIR"

if ((FAILED)); then
	echo "test.sh: FAILED" >&2
	exit 1
fi
echo "test.sh: all checks passed"
