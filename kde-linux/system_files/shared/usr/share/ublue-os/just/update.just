# vim: set ft=make :

alias upgrade := update

# Update system, flatpaks and homebrew packages all at once
update:
    #!/usr/bin/env bash

    set -eou pipefail

    if systemctl is-active --quiet systemd-sysupdate-update.service; then
        echo "automatic updates are currently running, use \`journalctl -fexu systemd-sysupdate-update.service\` to see logs"
        exit 1
    fi

    if systemd-detect-virt --container -q; then
      echo "Running inside a container environment, nothing to upgrade"
      exit 1
    fi

    # Downloads the new image next to the booted one; it is used from the next boot on
    run0 updatectl update

    # Updates system Flatpaks
    if flatpak remotes | grep -q system; then
        flatpak update -y
    fi
    # Update user Flatpaks
    if flatpak remotes | grep -q user; then
        flatpak update --user -y
    fi
    # Guard Brew if the user does not own brew/doesn't exist
    if [[ -O /home/linuxbrew/.linuxbrew/bin/brew ]]; then
        # Upgrade will run brew update if needed
        /home/linuxbrew/.linuxbrew/bin/brew upgrade -y
    fi

alias auto-update := toggle-updates

# Turn automatic updates on or off
toggle-updates ACTION="prompt":
    #!/usr/bin/bash
    TIMER="systemd-sysupdate-update.timer"
    # preset-all runs after every update and disables units without a preset, so the choice is kept as a preset
    PRESET="/etc/systemd/system-preset/50-aurora-auto-update.preset"
    CURRENT_STATE="disabled"
    if systemctl is-enabled -q "$TIMER"; then
        CURRENT_STATE="enabled"
    fi

    echo "Automatic updates are currently ${CURRENT_STATE}"
    SELECTED_OPTION="$(gum choose --header="Toggle automatic updates?" "Enable" "Disable" "Cancel")"
    [[ "${SELECTED_OPTION}" == "Cancel" || "${SELECTED_OPTION}" == "" ]] && exit 0

    if [ "${SELECTED_OPTION}" == "Enable" ] ; then
        run0 sh -c "mkdir -p /etc/systemd/system-preset && echo 'enable $TIMER' > '$PRESET' && systemctl enable --now '$TIMER'"
        echo "Updates have been enabled"
    elif [ "${SELECTED_OPTION}" == "Disable" ] ; then
        run0 sh -c "mkdir -p /etc/systemd/system-preset && echo 'disable $TIMER' > '$PRESET' && systemctl disable --now '$TIMER'"
        echo "Updates have been disabled"
    fi
