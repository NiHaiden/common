# Aurora common files for KDE Linux

This directory makes Aurora's shared system files usable in a [KDE Linux](https://invent.kde.org/kde-linux/kde-linux)
(BuildStream edition) image. KDE Linux ships an erofs `/usr`, a UKI and systemd-sysupdate. It has no rpm, dnf,
rpm-ostree, bootc, uupd, akmods, SELinux or pkexec.

Files outside `kde-linux/` stay untouched, so this branch rebases cleanly on upstream `main`.

## Layout

| Path | Purpose |
| --- | --- |
| `install.sh DESTDIR [--dx]` | Installs everything into `DESTDIR` (a BuildStream `%{install-root}`). |
| `exclude.txt` | Paths from `system_files/shared` and `system_files/dx` that are not installed, each with its reason. |
| `system_files/shared`, `system_files/dx` | KDE Linux replacements and additions, overlaid on top of the upstream files. |
| `test.sh` | Self-check: runs `install.sh` into temp dirs and checks the result. |

## What install.sh does

It builds the tree in a scratch dir and copies the result into `DESTDIR`, so excludes and moves never touch files that
are already in `DESTDIR`. The steps run in this order:

1. **Logos.** Same paths and symlinks as the logos stage of `../Containerfile`. The PNG renders (`usr/share/pixmaps/*.png`,
   `usr/share/plymouth/themes/spinner/*watermark.png`) use `rsvg-convert` instead of ImageMagick. A small python step
   pads the SVG the way `magick -resize -gravity center -extent` does. Without `rsvg-convert`, the PNGs are skipped with
   a warning. Also creates `aurora_logo.svgz` with `gzip -n`.
2. **Upstream files.** `system_files/shared` (plus `system_files/dx` with `--dx`), minus `exclude.txt`.
3. **Branding.** `branding/system_files` from the submodule, if it is checked out. If not, it prints a warning.
4. **Overlays.** `kde-linux/system_files/shared` (plus `dx` with `--dx`).
5. **Look-and-feel.** Copies `plasmoidsetupscripts`, `splash` and `layouts` from the dark look-and-feel to the light one,
   as `../Containerfile` does. This runs after the overlays, so overlays reach both themes.
6. **Plasma defaults.** Moves `usr/share/kde-settings/kde-profile/default/xdg/*` to `etc/xdg/`. Nothing on KDE Linux adds
   the kde-profile dir to `XDG_CONFIG_DIRS`. `/etc` reaches existing installs through etc-factory, which does a 3-way
   merge and keeps user edits.

The installer needs `bash`, coreutils, findutils, `gzip` and `python3`; `rsvg-convert` (librsvg) is optional. It does
not need network access, `just` or ImageMagick. `/tmp` must be writable. The freedesktop-sdk 26.08 runtime has all of
these tools, including `rsvg-convert` 2.63.4.

The `nvidia/` tree and the wallpapers are not installed. Wallpapers belong in a separate element built from
https://github.com/ublue-os/artwork (`wallpapers/aurora/`), with the `default.jxl`/`default.xml`/`Aurora` links from
`../Containerfile`.

## BuildStream element

The element below is a sketch. Check the element names against the junctions you use.

```yaml
kind: manual

build-depends:
- kde-linux-packages.bst:kde-buildstream.bst:freedesktop-sdk.bst:public-stacks/runtime-gnu.bst
- kde-linux-packages.bst:kde-buildstream.bst:freedesktop-sdk.bst:components/python3.bst
- kde-linux-packages.bst:kde-buildstream.bst:freedesktop-sdk.bst:components/librsvg.bst

sources:
- kind: git_repo        # also checks out the branding submodule
  url: github:NiHaiden/common.git
  track: kde-linux
  ref: <commit>

config:
  install-commands:
  - bash kde-linux/install.sh "%{install-root}"          # add --dx for the developer edition
```

## Excluded and replaced files

See `exclude.txt` for the dropped files and the reason for each one. Overlays (same path, KDE Linux version):

| File | Change |
| --- | --- |
| `usr/share/ublue-os/just/00-entry.just` | Drops the `changelog.just` and `anticheat.just` imports. |
| `usr/share/ublue-os/just/update.just` | `update` runs `run0 updatectl update`, then updates Flatpaks and Homebrew (`/home/linuxbrew`, not `/var/home`). `toggle-updates` toggles `systemd-sysupdate-update.timer`. |
| `usr/share/ublue-os/just/system.just` | Drops `toggle-devmode`/`devmode` (bootc rebase), `toggle-iwd` (KDE Linux never used iwd) and the switch-stream aliases. `rebase-helper` becomes `rollback-helper`, which boots or pins an older version with `bootctl`. `dx-group` uses `run0` and only offers groups that exist. `install-system-flatpaks` detects dx by its files, because there is no `image-info.json`. `toggle-tailscale` keeps the choice as a preset. |
| `usr/share/ublue-os/just/default.just` | `clean-system` runs `updatectl vacuum` instead of rpm-ostree cleanup. `check-local-overrides` diffs `/usr/share/factory/etc`. Drops `enroll-secure-boot-key` (no akmods key) and `device-info` (bootc, fpaste). |
| `usr/share/ublue-os/just/shared.just` | Drops `powerwash` (`bootc install reset`). |
| `usr/bin/ublue-image-info.sh`, `usr/share/ublue-os/motd/env.sh` | Read `IMAGE_ID`/`IMAGE_VERSION` from os-release instead of `image-info.json`. |
| `usr/share/ublue-os/motd/tips/10-tips.md` | Drops the bootc, rebase, changelog, anticheat and "Tailscale is included" tips. |
| `usr/lib/systemd/system/ublue-system-setup.service` | No `After=rpm-ostreed.service`. |
| `usr/share/ublue-os/system-setup.hooks.d/10-framework.sh` | Drops the rpm-ostree karg changes. KDE Linux kargs are part of the signed UKI. |
| `usr/share/ublue-os/system-setup.hooks.d/99-flatpaks.sh` | The Firefox config hook, moved here from the pkexec-only privileged setup. |
| `usr/share/applications/dev.getaurora.boot-to-windows.desktop` | Runs the script without pkexec; the script elevates with `sudo` (run0). |
| `etc/bazaar/bazaar.yaml` | Comment only; uupd no longer handles background updates. |
| `usr/lib/systemd/{system,user}-preset/89-aurora*.preset` | New. KDE Linux presets `disable *` and re-runs `preset-all` after every update. |
| `etc/xdg/fastfetch/config.jsonc` | New. Links to `usr/share/ublue-os/fastfetch.jsonc`, so plain `fastfetch` shows Aurora's logo. The `fastfetch` alias only exists in login shells and fish, and Konsole starts non-login zsh, KDE Linux's default shell. |
| `usr/share/ublue-os/fastfetch.jsonc` | Drops the Stargazers and Bazaar Installs lines, because nothing provides their count files here. The editor line is skipped when `$EDITOR` is unset. |
| `usr/share/ublue-os/fish/themes/Aurora.theme`, `usr/share/fish/vendor_conf.d/aurora-theme.fish` | New. Aurora fish theme with `[light]`/`[dark]`/`[unknown]` sections, in the logo colors. The snippet makes it the default in interactive shells, replacing only unset colors and fish's own defaults, so universal variables, `fish_frozen_theme.fish` and `config.fish` win. Fish 4.9 has no system themes dir, so the snippet wraps fish's private `__fish_theme_paths` to make `fish_config theme list/choose Aurora` work. `fish_config theme show` previews Aurora in default colors (the preview child runs `--no-config`); use `fish_config theme choose Aurora`. Nothing here is KDE Linux specific; it could go upstream. |
| `usr/share/fish/vendor_functions.d/fish_prompt.fish` | Sets `fish_color_user` only if it is unset, so the theme's user color shows. |

`ujust toggle-updates` and `ujust toggle-tailscale` write `/etc/systemd/system-preset/50-aurora-*.preset`, so the
`preset-all` run after an update does not undo the user's choice.

## Vendored files

These files were downloaded at build time by `../Containerfile`. Here they are stored in the repo instead.

| File in `system_files/shared` | Source | License |
| --- | --- | --- |
| `usr/share/plasma/look-and-feel/dev.getaurora.aurora.desktop/contents/splash/images/{busywidget,kde,plasma}.svgz` | https://invent.kde.org/plasma/plasma-workspace/-/tree/d3b5a422e586ee578efadfe462d0d0b5546aaa3b/lookandfeel/org.kde.breeze/contents/splash/images | GPL-2.0-or-later (Breeze look-and-feel, plasma-workspace) |
| `usr/lib/udev/rules.d/70-u2f.rules` | https://raw.githubusercontent.com/Yubico/libfido2/822bad114652836972d94e5247409573d15bf208/udev/70-u2f.rules | BSD-2-Clause (header in file) |
| `usr/share/bash-completion/completions/ujust` | `JUST_COMPLETE=bash just \| sed -E 's/just/ujust/g'` with just 1.59.0 | generated |

## Notes for the KDE Linux side

- **Files KDE Linux overwrites.** KDE Linux's `mkosi.extra` and `mkosi.postinst.chroot` run after the BuildStream rootfs
  and overwrite these files: `/etc/xdg/kcm-about-distrorc`, `/usr/share/icons/default/index.theme` and the plymouth theme.
  The postinst keeps only `breeze-bgrt`, so the spinner watermark is deleted. To use Aurora's versions, change them in
  the KDE Linux layer (for the plymouth logo, copy `spinner/watermark.png` to `breeze-bgrt/watermark.png`).
- **Branding.** os-release, `LOGO=`, `/etc/issue`, the Calamares branding and the sysupdate sources/`kde-linux-sysupdated`
  are not handled here.
- **Runtime dependencies** of the installed scripts:
  - Not in the KDE Linux image (add them): `just` (FDX `components/just.bst`, needed by `ujust`), `gum` (ujust prompts),
    `glow` (motd), Nerd Fonts Symbols Only (motd/fastfetch glyphs), `tailscale` (`toggle-tailscale`).
  - Also needed (check that the image has them): `jq`, `envsubst` (gettext), `fastfetch`, `curl`, `flatpak`, `updatectl`,
    `bootctl`, `run0`, `efibootmgr` + `kdialog` (boot-to-windows), `notify-send`, `qdbus`/`qdbus-qt6`, `dmidecode`,
    `systemd-cryptenroll`.
  - Homebrew itself is installed by the user (KDE Linux ships `/etc/profile.d/brew.sh`).
- **Dropped behaviour.**
  - Aurora's `/etc/zsh` is not installed, because KDE Linux's zsh config wins.
  - The pkexec-based privileged user setup is gone; it only set the tailscale operator and the Firefox prefs.
  - The Framework karg fixes (`nomodeset` removal, `module_blacklist=hid_sensor_hub`) need to go into the UKI command line.
- **Flatpak overrides.** The files in `usr/share/factory/var/lib/flatpak/overrides/` are linked into `/var/lib/flatpak`
  by `tmpfiles.d` `L` lines, only where no override exists yet.
- **Bazaar.** Bazaar's config stays next to Discover. KDE Linux needs Discover for OS updates.

## Testing

```sh
git submodule update --init   # optional, also checks the branding files
kde-linux/test.sh
```

`test.sh` checks the following:

- `install.sh` works with and without `--dx`.
- The key files exist and the PNG renders have the right sizes (when `rsvg-convert` is available).
- Excluded files are absent, and every `exclude.txt` entry still exists upstream (this catches renames when rebasing).
- No installed text file mentions rpm-ostree, dnf, bootc, uupd or pkexec.
- There are no dangling symlinks.
- `Aurora.theme` has only comments, sections and `fish_*color_*` lines with hex colors, and every section sets the same
  variables. With `fish` on the host: fish lists and loads the theme, it is the interactive default with and without
  the `__fish_theme_paths` hook, user colors win, and the installed `.fish` files pass `fish -n`.
- Shell scripts and the bash bodies of the ujust recipes pass `bash -n`. The justfiles must parse (when `just` is
  available).
- Files that already exist in `DESTDIR` are left alone.
