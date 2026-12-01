# Aurora's fish theme (usr/share/ublue-os/fish/themes/Aurora.theme): lists it in `fish_config theme`
# and makes it the default colors in interactive shells.
# User choices win: universal variables, conf.d/fish_frozen_theme.fish and config.fish set colors without
# fish's --theme= marker, and only unset colors and fish's own defaults (--theme=default) are replaced.
# To opt out, create an empty ~/.config/fish/conf.d/aurora-theme.fish.
set -l aurora_theme_dir (path normalize (status dirname)/../../ublue-os/fish/themes)

# shortcut: hooks fish's private __fish_theme_paths (fish 4.9) because fish has no system theme dir; replace with a vendor themes dir if fish adds one
# `fish_config theme show` previews Aurora in default colors (the preview child runs --no-config); use `fish_config theme choose Aurora`.
if functions -q __fish_theme_paths; and not functions -q __aurora_upstream_theme_paths
    functions --copy __fish_theme_paths __aurora_upstream_theme_paths
    function __fish_theme_paths -V aurora_theme_dir
        __aurora_upstream_theme_paths $argv
        if set -q argv[1]
            path filter -f -- $aurora_theme_dir/$argv.theme
        else
            for theme in $aurora_theme_dir/*.theme
                echo $theme
            end
        end
    end
end

status is-interactive; or return
functions -q __aurora_theme_apply; and return

# Builtins only (no `fish_config theme choose`, which runs cat), and no dependency on the hook above.
function __aurora_theme_apply --on-variable fish_terminal_color_theme -V aurora_theme_dir
    set -l wanted dark
    test "$fish_terminal_color_theme" = light; and set wanted light
    set -l section
    while read -l line
        if set -l name (string match -rg '^\[(\w+)\]$' -- $line)
            set section $name
            continue
        end
        test "$section" = $wanted; or continue
        set -l toks (string split -n ' ' -- $line)
        string match -rq '^fish_(pager_)?color_' -- $toks[1]; or continue
        set -l name $toks[1]
        if not set -q $name; or contains -- --theme=default $$name; or contains -- --theme=Aurora $$name
            set -g $name $toks[2..] --theme=Aurora
        end
    end <$aurora_theme_dir/Aurora.theme
end
__aurora_theme_apply
