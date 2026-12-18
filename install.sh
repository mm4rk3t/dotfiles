#!/usr/bin/env bash
# Bootstrap this i3 desktop on a fresh Fedora install.
#
#   git clone git@github.com:mm4rk3t/dotfiles.git ~/dotfiles
#   ~/dotfiles/install.sh              # everything
#   ~/dotfiles/install.sh --no-packages  # only link configs + regenerate colors
#   ~/dotfiles/install.sh --reset-wallpaper  # also go back to the default wallpaper
#   ~/dotfiles/install.sh --personal     # also my personal layer (personal/install.sh)
#
# A fresh install sets the default wallpaper. Re-runs keep the one you picked
# last (~/.fehbg) unless --reset-wallpaper is given.
#
# Safe to re-run: packages already installed are skipped, and any existing
# file that would be replaced by a symlink is moved to ~/.dotfiles-backup/<ts>/.
set -euo pipefail

# Run as yourself: the script calls sudo where it needs it. Under sudo, $HOME
# is /root and every config would be linked into root's home instead.
if [[ $EUID -eq 0 ]]; then
    echo "Do not run install.sh as root or with sudo; run it as your user." >&2
    exit 1
fi

export PATH="$HOME/.local/bin:$PATH"
DOTFILES="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STOW_PACKAGES=(i3 polybar rofi alacritty picom wallust gtk zsh nvim wallpaper autostart bin fonts fontconfig volumeicon applications xfce newsboat)
DEFAULT_WALLPAPER="$HOME/Pictures/wallpapers/moonlit-road.jpg"
BACKUP_DIR="$HOME/.dotfiles-backup/$(date +%Y%m%d-%H%M%S)"

INSTALL_PACKAGES=1
RESET_WALLPAPER=0
PERSONAL=0
for arg in "$@"; do
    case "$arg" in
        --no-packages) INSTALL_PACKAGES=0 ;;
        --reset-wallpaper) RESET_WALLPAPER=1 ;;
        --personal) PERSONAL=1 ;;
        *) echo "Unknown option: $arg (use --no-packages, --reset-wallpaper, --personal)" >&2; exit 1 ;;
    esac
done

log() { printf '\033[1;31m==>\033[0m %s\n' "$*"; }

# Read a package list, dropping comments and blank lines.
read_list() { sed -e 's/#.*//' -e '/^[[:space:]]*$/d' "$1"; }

install_packages() {
    if ! command -v dnf >/dev/null; then
        log "dnf not found - this installer targets Fedora. Install packages/dnf.txt manually."
        return
    fi

    log "Installing dnf packages"
    sudo dnf install -y dnf-plugins-core
    mapfile -t pkgs < <(read_list "$DOTFILES/packages/dnf.txt")
    sudo dnf install -y "${pkgs[@]}"

    log "Enabling COPR repos"
    while read -r repo pkg; do
        sudo dnf copr enable -y "$repo"
        if rpm -q "$pkg" >/dev/null; then
            echo "$pkg already installed"
        elif [[ "$pkg" == i3lock-color ]] && rpm -q i3lock >/dev/null; then
            # i3lock-color ships the same files as the stock i3lock but doesn't
            # declare a conflict, so --allowerasing won't remove it. Swap explicitly.
            sudo dnf swap -y i3lock i3lock-color
        else
            sudo dnf install -y "$pkg"
        fi
    done < <(read_list "$DOTFILES/packages/copr.txt")

    log "Installing cargo crates"
    while read -r crate version; do
        if cargo install --list | grep -q "^$crate v$version:"; then
            echo "$crate $version already installed"
        else
            cargo install --locked "$crate" --version "$version"
        fi
    done < <(read_list "$DOTFILES/packages/cargo.txt")

    if [[ ! -d "$HOME/.oh-my-zsh" ]]; then
        log "Installing oh-my-zsh"
        RUNZSH=no CHSH=no KEEP_ZSHRC=yes sh -c \
            "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)"
    fi

    if [[ "$(getent passwd "$USER" | cut -d: -f7)" != "$(command -v zsh)" ]]; then
        log "Setting zsh as login shell"
        sudo chsh -s "$(command -v zsh)" "$USER"
    fi
}

# AppImages live in ~/Applications; ~/.local/bin/<name> points at each one so
# the tracked desktop entries can use a plain Exec= instead of a home path.
# Re-runs keep the file you have; delete it to fetch the latest release.
install_appimages() {
    log "Installing AppImages"
    mkdir -p "$HOME/Applications" "$HOME/.local/bin"
    local name file url
    while read -r name file url; do
        if [[ ! -e "$HOME/Applications/$file" ]]; then
            curl -fL --progress-bar -o "$HOME/Applications/$file.part" "$url"
            chmod +x "$HOME/Applications/$file.part"
            mv "$HOME/Applications/$file.part" "$HOME/Applications/$file"
        else
            echo "$file already installed"
        fi
        ln -sfn "$HOME/Applications/$file" "$HOME/.local/bin/$name"
    done < <(read_list "$DOTFILES/packages/appimage.txt")
}

install_gtk_theme() {
    log "Installing GTK theme Material-Black-Blueberry"
    mkdir -p "$HOME/.local/share/themes"
    tar -xzf "$DOTFILES/assets/Material-Black-Blueberry.tar.gz" -C "$HOME/.local/share/themes"
}

# Move real files out of the way so stow can create its symlinks.
backup_conflicts() {
    local pkg=$1 rel target
    while IFS= read -r -d '' rel; do
        rel="${rel#./}"
        target="$HOME/$rel"
        if [[ -e "$target" || -L "$target" ]] && [[ "$(readlink -f "$target")" != "$DOTFILES/$pkg/$rel" ]]; then
            mkdir -p "$BACKUP_DIR/$(dirname "$rel")"
            mv "$target" "$BACKUP_DIR/$rel"
            echo "backed up ~/$rel"
        fi
    done < <(cd "$DOTFILES/$pkg" && find . -type f -print0)
}

link_dotfiles() {
    log "Linking dotfiles with stow"
    for pkg in "${STOW_PACKAGES[@]}"; do
        backup_conflicts "$pkg"
        # --no-folding keeps real directories in ~/.config, so files wallust
        # generates (colors.conf, lock.sh, dunstrc...) never land in the repo.
        stow --no-folding --restow -d "$DOTFILES" -t "$HOME" "$pkg"
    done
    # Flameshot writes UI state (draw color, sizes...) back into its config, so
    # it gets a copy of the tracked defaults instead of a symlink into the repo.
    mkdir -p "$HOME/.config/flameshot"
    [[ -e "$HOME/.config/flameshot/flameshot.ini" ]] ||
        sed "s|@HOME@|$HOME|g" "$DOTFILES/system/flameshot/flameshot.ini" > "$HOME/.config/flameshot/flameshot.ini"
    # Default feed list, copied so you can replace it with your own
    mkdir -p "$HOME/.config/newsboat"
    [[ -e "$HOME/.config/newsboat/urls" ]] ||
        cp "$DOTFILES/system/newsboat/urls" "$HOME/.config/newsboat/urls"
    # WeeChat saves its config by renaming a temp file over it, which would
    # replace a stow symlink, so it also gets a copy (sec.conf is never tracked).
    if [[ ! -e "$HOME/.config/weechat/weechat.conf" ]]; then
        mkdir -p "$HOME/.config/weechat"
        install -m 600 "$DOTFILES"/system/weechat/*.conf "$HOME/.config/weechat/"
    fi
    # Fedora's imsettings (/etc/X11/xinit/xinitrc.d/50-xinput.sh) resets
    # XMODIFIERS/GTK_IM_MODULE/QT_IM_MODULE at login, after ~/.xprofile, to
    # "none" unless the user xinputrc picks an input method. Pick ibus.
    mkdir -p "$HOME/.config/imsettings"
    ln -sfn /etc/X11/xinit/xinput.d/ibus.conf "$HOME/.config/imsettings/xinputrc"
    [[ -d "$BACKUP_DIR" ]] && log "Previous files saved in $BACKUP_DIR"
    fc-cache -f "$HOME/.local/share/fonts" >/dev/null
}

install_udev_rules() {
    log "Installing udev rule for monitor hotplug"
    sudo cp "$DOTFILES/system/systemd/monitor-hotplug@.service" /etc/systemd/system/
    sed "s/hotplug@@USER@/hotplug@$USER/" "$DOTFILES/system/udev/95-monitor-hotplug.rules" \
        | sudo tee /etc/udev/rules.d/95-monitor-hotplug.rules >/dev/null
    sudo systemctl daemon-reload
    sudo udevadm control --reload
}

enable_user_services() {
    log "Enabling Bluetooth audio auto-switch"
    systemctl --user daemon-reload
    systemctl --user enable --now bt-audio-autoswitch.service
}

# Dark mode for GTK4/libadwaita and Electron/Chromium apps (they read the
# portal setting, not settings.ini), and the wallust-recolored GTK theme.
set_theme() {
    log "Building the wallust GTK theme and enabling dark mode"
    "$DOTFILES/bin/.local/bin/gtk-theme-wallust"
    # GTK settings.ini, gsettings and Burp, for the current light/dark mode
    "$DOTFILES/bin/.local/bin/theme-mode" apply
}

# The wallpaper set_wallpaper.sh restores at login is the one in ~/.fehbg.
# Point it at the default on a fresh install or with --reset-wallpaper;
# otherwise keep the user's last pick. WALLPAPER is what colors and the login
# screen are built from below.
choose_wallpaper() {
    local current
    current="$(sed -n "s/.*'\(.*\)'.*/\1/p" "$HOME/.fehbg" 2>/dev/null | tail -1 || true)"
    if (( RESET_WALLPAPER )) || [[ ! -f "$current" ]]; then
        log "Setting the default wallpaper ($(basename "$DEFAULT_WALLPAPER"))"
        printf "#!/bin/sh\nfeh --no-fehbg --bg-fill '%s' \n" "$DEFAULT_WALLPAPER" > "$HOME/.fehbg"
        chmod +x "$HOME/.fehbg"
        WALLPAPER="$DEFAULT_WALLPAPER"
    else
        log "Keeping the current wallpaper ($(basename "$current")); --reset-wallpaper picks the default"
        WALLPAPER="$current"
    fi
}

sync_login_screen() {
    log "Matching the LightDM login screen to the desktop"
    "$DOTFILES/bin/.local/bin/sync-lightdm" "$WALLPAPER"
}

generate_colors() {
    log "Generating colors from the wallpaper with wallust"
    mkdir -p "$HOME/Pictures/sc" "$HOME/.cache/wallust"
    "$HOME/.cargo/bin/wallust" run -s -p "$("$DOTFILES/bin/.local/bin/theme-mode")16" "$WALLPAPER"
    chmod +x "$HOME/.config/i3/scripts/lock.sh"
}

# Inside a running i3 session, show the change now instead of at next login
apply_wallpaper_now() {
    if [[ -n "${DISPLAY:-}" ]] && i3-msg -t get_version >/dev/null 2>&1; then
        log "Applying the wallpaper to the running session"
        "$HOME/.config/i3/scripts/set_wallpaper.sh" "$WALLPAPER" >/dev/null
    fi
}

(( INSTALL_PACKAGES )) && install_packages
(( INSTALL_PACKAGES )) && install_appimages
install_gtk_theme
link_dotfiles
install_udev_rules
enable_user_services
choose_wallpaper
generate_colors
set_theme
sync_login_screen
apply_wallpaper_now

# Opt-in: apps, AI agents and repos that only make sense on my own machines
if (( PERSONAL )); then
    personal_args=()
    (( INSTALL_PACKAGES )) || personal_args+=(--no-packages)
    "$DOTFILES/personal/install.sh" "${personal_args[@]}"
fi

log "Done. Log out and pick i3 at the login screen (or press \$mod+Shift+r if already in i3)."
