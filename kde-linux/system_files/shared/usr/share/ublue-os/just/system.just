# vim: set ft=make :
########################
### aurora-system.just
########################
## Standardized verbs
# configure- = configure something that is pre-installed on the image
# install-   = install something, no uninstall or configuration provided
# setup-     = install something and also provide configuration and/or uninstallation options
# toggle-    = turn something on/off, logic can be automatic or manual selection
# fix-       = apply fix/patch/workaround for something
# foo        = no verb is used for shortcuts or something deemed important enough to use a super memorable name

# Run a one minute system benchmark
[group('System')]
benchmark:
    #!/usr/bin/env bash
    if ! type -P "stress-ng" &>/dev/null ; then
        if gum confirm "Stress does not seem to be on your path, do you wish to install it?" ; then
            set -eu
            brew install stress-ng
            brew link stress-ng
            set +eu
        else
            exit 0
        fi
    fi

    echo 'Running a 1 minute benchmark ...'
    trap popd EXIT
    pushd $(mktemp -d)
    stress-ng --matrix 0 -t 1m --times

# Configure Aurora-CLI Terminal Experience with Brew
[group('System')]
[no-exit-message]
aurora-cli:
    @ublue-bling
    brew bundle --file=/usr/share/ublue-os/homebrew/cli.Brewfile

# alias for install-fonts
aurora-fonts:
    @ujust install-fonts

# Install fonts from brew
[group('System')]
install-fonts:
    #!/usr/bin/bash
    echo "Installing extra fonts..."
    brew bundle --file /usr/share/ublue-os/homebrew/fonts.Brewfile

# Configure docker,incus-admin,libvirt, container manager, serial permissions
[group('System')]
dx-group:
    #!/usr/bin/env bash
    set -euo pipefail

    if [ "$EUID" -eq 0 ]; then
      echo "This script should not be run as root."
      exit 1
    fi

    # Only offer groups that exist on this image
    GROUPS_ADD=()
    for group_name in docker incus-admin libvirt dialout; do
        if getent group "$group_name" >/dev/null; then
            GROUPS_ADD+=("$group_name")
        fi
    done
    if [[ ${#GROUPS_ADD[@]} -eq 0 ]]; then
        echo "None of the groups docker, incus-admin, libvirt or dialout exist on this system."
        exit 0
    fi

    echo "Note that this has security implications and may allow writing to critical system files without authentication."
    echo "See: https://docs.docker.com/engine/install/linux-postinstall/#manage-docker-as-a-non-root-user"

    SELECTED_GROUPS=$(gum choose --no-limit --header="Select groups (with spacebar key) to add your \"${USER}\" user account to:" "${GROUPS_ADD[@]}")

    if [[ -n "$SELECTED_GROUPS" ]]; then
      mapfile -t TARGET_GROUPS <<< "$SELECTED_GROUPS"

      ALL_SELECTED_GROUPS=$(IFS=,; echo "${TARGET_GROUPS[*]}")

      echo "Adding \"${USER}\" to selected groups: ${ALL_SELECTED_GROUPS}"

      run0 usermod -aG "$ALL_SELECTED_GROUPS" "$USER"

      echo "Reboot system and log back in for changes to take effect."
    else
      echo "No groups selected."
    fi

# Install system flatpaks for rebasers
[group('System')]
install-system-flatpaks $confirm="1" $dx_only="0":
    #!/usr/bin/env bash
    # KDE Linux has no image-info.json; only the dx edition ships this file
    if [[ -e /usr/libexec/aurora-dx-user-vscode ]] ; then
        ADD_DEVMODE="${ADD_DEVMODE:-1}"
    fi
    if [ "${ADD_DEVMODE:-0}" == "1" ] ; then
        if [ "$confirm" != 0 ] ; then
            gum confirm "Install development flatpaks?" || exit 0
        fi
        brew bundle --file="${TARGET_FLATPAK_FILE:-/usr/share/ublue-os/homebrew/system-dx-flatpaks.Brewfile}"
    fi
    [ "$dx_only" == 1 ] && exit 0
    if [ "$confirm" != 0 ] ; then
        gum confirm "Install system flatpaks?" || exit 0
    fi
    brew bundle --file="${TARGET_FLATPAK_FILE:-/usr/share/ublue-os/homebrew/system-flatpaks.Brewfile}"

alias rebase-helper := rollback-helper

# Boot a previous system version once, or pin one as the default
[group('System')]
rollback-helper:
    #!/usr/bin/bash
    set -euo pipefail
    ENTRIES_JSON="$(bootctl list --json=short 2>/dev/null || run0 bootctl list --json=short)"
    mapfile -t ENTRIES < <(jq -r '.[] | select(.type == "type2") | .id' <<<"$ENTRIES_JSON")
    if [[ ${#ENTRIES[@]} -eq 0 ]]; then
        echo "No system versions found in the boot menu."
        exit 1
    fi
    ACTION="$(gum choose --header="Booted: $(jq -r '.[] | select(.isSelected) | .id' <<<"$ENTRIES_JSON")" \
        "Boot a version once" "Pin a version" "Unpin (always boot the newest version)" "Cancel")"
    case "$ACTION" in
      "Boot a version once")
        ENTRY="$(gum choose --header="Version to boot once:" "${ENTRIES[@]}")"
        run0 bootctl set-oneshot "$ENTRY"
        echo "${ENTRY} will be used on the next boot only. Reboot to use it."
        ;;
      "Pin a version")
        ENTRY="$(gum choose --header="Version to boot from now on:" "${ENTRIES[@]}")"
        run0 bootctl set-default "$ENTRY"
        echo "${ENTRY} is now the default. Updates still download new versions; run 'ujust rollback-helper' again to unpin."
        ;;
      "Unpin (always boot the newest version)")
        run0 bootctl set-default ""
        echo "The newest version will be booted again."
        ;;
    esac

# Toggle tailscale
[group('System')]
toggle-tailscale:
    #!/bin/bash
    set -euo pipefail
    source /usr/lib/os-release

    TAILSCALED_STATUS="$(systemctl is-enabled tailscaled || true )"

    if [ "$TAILSCALED_STATUS" == "enabled" ] || [ "$TAILSCALED_STATUS" == "disabled" ]; then
        TAILSCALED="Installed"
    else
        TAILSCALED="Not Found"
        echo "Unable to enable or disable Tailscale."
        echo "The tailscaled service must be present and either enabled or disabled to run this script."
        echo "tailscaled service status: $TAILSCALED_STATUS"
    fi


    if [ "$TAILSCALED" == "Installed" ]; then
        echo "Enable or disable Tailscale?"
        TS_OPTION=$(gum choose "Enable" "Disable")

        if [ "$TS_OPTION" = "Enable" ]; then
            # preset-all runs after every update, so the choice is also kept as a preset
            run0 sh -c "mkdir -p /etc/systemd/system-preset && echo 'enable tailscaled.service' > /etc/systemd/system-preset/50-aurora-tailscale.preset && systemctl enable --now tailscaled"
            TAILSCALED_STATUS="$(systemctl is-enabled tailscaled || true )"
            if [ "$TAILSCALED_STATUS" == "enabled" ]; then
                echo "Tailscale is enabled."
                echo "If this is your first time using Tailscale, setup is necessary."
                echo "Refer to Tailscale's documentation at https://tailscale.com/kb/1346/start."
            fi
        elif [ "$TS_OPTION" = "Disable" ]; then
            # preset-all runs after every update, so the choice is also kept as a preset
            run0 sh -c "mkdir -p /etc/systemd/system-preset && echo 'disable tailscaled.service' > /etc/systemd/system-preset/50-aurora-tailscale.preset && systemctl disable --now tailscaled"
            TAILSCALED_STATUS="$(systemctl is-enabled tailscaled || true )"
            if [ "$TAILSCALED_STATUS" == "disabled" ]; then
                echo "Tailscale is disabled."
            fi
        fi
    fi

# Automatically download Bluefin's monthly dinosaur wallpapers
[group('System')]
toggle-dinosaurs hemisphere="north":
    #!/bin/bash
    if [[ "{{ hemisphere }}" != "north" && "{{ hemisphere }}" != "south" ]]; then
        echo "Error: Invalid hemisphere '{{ hemisphere }}'. Must be 'north' or 'south'."
        exit 1
    fi

    DINOSAUR_STATUS="$(systemctl --user is-enabled bluefin-wallpaper@{{ hemisphere }}.service 2>/dev/null || echo 'disabled')"

    echo "Bluefin dinosaur wallpapers ({{ hemisphere }}ern hemisphere) are currently: $DINOSAUR_STATUS"

    if [ "$DINOSAUR_STATUS" == "enabled" ]; then
        echo "Disable Bluefin dinosaur wallpapers?"
        OPTION=$(gum choose "Disable" "Cancel")
        if [ "$OPTION" = "Disable" ]; then
            systemctl --user disable --now bluefin-wallpaper@{{ hemisphere }}.service

            # set the default wallpaper again when disabling
            qdbus-qt6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "
                var allDesktops = desktops();
                for (var i = 0; i < allDesktops.length; i++) {
                    var d = allDesktops[i];
                    d.wallpaperPlugin = \"org.kde.image\";
                    d.currentConfigGroup = Array(\"Wallpaper\", \"org.kde.image\", \"General\");
                    d.writeConfig(\"Image\", \"file:///usr/share/backgrounds/default.jxl\");
                }
              "
            echo "Bluefin dinosaur wallpapers ({{ hemisphere }}ern hemisphere) disabled."
            echo "Disabling Dinosaurs. Deploying Coneheads again."
            echo "Wallpaper files remain in ~/.local/share/wallpapers/Bluefin/"
        fi
    else
        echo "Enable Bluefin dinosaur wallpapers for the {{ hemisphere }}ern hemisphere?"
        OPTION=$(gum choose "Enable" "Cancel")
        if [ "$OPTION" = "Enable" ]; then
            mkdir -p ~/.local/share/wallpapers/Bluefin
            systemctl --user enable --now bluefin-wallpaper@{{ hemisphere }}.service

            sleep 1
            if systemctl --user is-active --quiet bluefin-wallpaper@{{ hemisphere }}.service; then
                echo "Bluefin dinosaur wallpapers ({{ hemisphere }}ern hemisphere) enabled!"
                echo "Wallpapers will be downloaded to ~/.local/share/wallpapers/Bluefin/"
                echo "The wallpaper will update automatically each month."
                filename="$HOME/.local/share/wallpapers/Bluefin/{{ hemisphere }}.avif"

                qdbus-qt6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "
                    var allDesktops = desktops();
                    for (var i = 0; i < allDesktops.length; i++) {
                        var d = allDesktops[i];
                        d.wallpaperPlugin = \"com.github.zzag.dynamic\";
                        d.currentConfigGroup = Array(\"Wallpaper\", \"com.github.zzag.dynamic\", \"General\");
                        d.writeConfig(\"Image\", \"file:///${filename}\");
                    }
                "
            else
                echo "Failed to start bluefin-wallpaper service."
                echo "Check the service status with:"
                echo "  systemctl --user status bluefin-wallpaper@{{ hemisphere }}.service"
            fi
        fi
    fi

# Configure Boot to Windows desktop entry
[group('System')]
configure-boot-to-windows:
    mkdir -p $HOME/.local/share/applications
    cp -r /usr/share/applications/dev.getaurora.boot-to-windows.desktop $HOME/.local/share/applications
    sed -i 's/Hidden=true/Hidden=false/' $HOME/.local/share/applications/dev.getaurora.boot-to-windows.desktop

# Setup and configure Sunshine Game Streaming host
[group('Apps')]
setup-sunshine ACTION="":
    #!/usr/bin/bash
    SERVICE_STATE="$(systemctl is-enabled --user app-dev.lizardbyte.app.Sunshine.service)"
    OPTION={{ ACTION }}
    if [ "$SERVICE_STATE" == "enabled" ]; then
        SERVICE_STATE="Enabled"
    else
        SERVICE_STATE="Disabled"
    fi
    if [ "$OPTION" == "help" ]; then
      echo "Usage: ujust setup-sunshine <option>"
      echo "  <option>: Specify the quick option to skip the prompt"
      echo "  Use 'enable' to enable the Sunshine service"
      echo "  Use 'disable' to disable the Sunshine service"
      echo "  Use 'portal' to open the Sunshine management portal"
      echo "  Use 'exit' to exit without making changes"
      exit 0
    elif [ "$OPTION" == "" ]; then
      echo "Service is $SERVICE_STATE"
      OPTION=$(gum choose "Enable" "Disable" "Open Portal" "Exit")
    fi
    if [[ "${OPTION,,}" =~ ^enable ]]; then
      systemctl enable --user --now app-dev.lizardbyte.app.Sunshine.service
    elif [[ "${OPTION,,}" =~ ^(remove|uninstall|disable) ]]; then
      systemctl disable --user --now app-dev.lizardbyte.app.Sunshine.service
    elif [[ "${OPTION,,}" =~ ^(portal|open) ]]; then
      echo "Opening Sunshine management portal..."
      xdg-open https://localhost:47990
    elif [[ "${OPTION,,}" =~ ^exit ]]; then
      echo "Exiting without making changes."
      exit 0
    fi
