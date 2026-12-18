# dotfiles

My Fedora + i3 desktop: polybar, rofi, dunst, alacritty, picom, i3lock-color, zsh (oh-my-zsh) and Neovim. Colors are generated from the wallpaper by [wallust](https://codeberg.org/explosion-mental/wallust).

![Desktop switching from dark to light mode and back](assets/demo.gif)

Light/dark mode (`theme-mode toggle`, or the sun icon in the bar) recolors i3, polybar, the terminals, Neovim and GTK apps live.

## New machine

```sh
sudo dnf install -y git
git clone git@github.com:mm4rk3t/dotfiles.git ~/dotfiles   # or: gh repo clone mm4rk3t/dotfiles ~/dotfiles
~/dotfiles/install.sh
```

Then log out and choose i3 at the login screen.

`install.sh` is safe to re-run. It:

1. Installs the packages in `packages/dnf.txt`, the COPR packages in `packages/copr.txt` (i3lock-color) and the cargo crates in `packages/cargo.txt` (wallust), and the AppImages in `packages/appimage.txt` (T3 Code) into `~/Applications`, each linked as a command in `~/.local/bin`. `xset` is among the dnf packages: the i3 config runs `xset s off s noblank -dpms` at login so the screen never blanks, turns off or locks on idle (it still locks on suspend).
2. Installs oh-my-zsh and sets zsh as the login shell.
3. Unpacks the GTK theme from `assets/` into `~/.local/share/themes`.
4. Symlinks every config into `$HOME` with GNU stow. Existing files are moved to `~/.dotfiles-backup/<timestamp>/` first.
5. Sets the default wallpaper (`moonlit-road.jpg`) on a fresh install and runs wallust on it to generate the color files. Re-runs keep the wallpaper you picked last.

Use `./install.sh --no-packages` to only relink configs and regenerate colors, and `./install.sh --reset-wallpaper` to switch back to the default wallpaper (for example after it changes in the repo). `./install.sh --personal` also installs my personal layer from [`personal/`](personal/README.md); without it nothing personal is touched. The flags can be combined.

## Layout

Each top-level directory is a stow package that mirrors `$HOME`:

| Package     | What it holds                                         |
|-------------|-------------------------------------------------------|
| `i3`        | i3 config, wallpaper script                           |
| `polybar`   | bar config (colors come from `~/.cache/wallust`)      |
| `rofi`      | launcher config                                       |
| `alacritty` | terminal config                                       |
| `picom`     | compositor config                                     |
| `wallust`   | wallust config and the templates for every app        |
| `gtk`       | GTK 2/3 theme settings                                |
| `zsh`       | `.zshrc`                                              |
| `nvim`      | Neovim config (lazy.nvim + neopywal)                  |
| `wallpaper` | the default wallpaper (`moonlit-road.jpg`)            |
| `autostart` | XDG autostart entries                                 |
| `bin`       | scripts in `~/.local/bin` (theme-mode, random-wallpaper...) |
| `fonts`, `fontconfig` | bundled fonts and fontconfig rules          |
| `volumeicon`, `applications`, `xfce` | tray volume, desktop entries, xfce bits |
| `newsboat`  | RSS reader config (the default feed list is in `system/newsboat/`) |

Input methods: `install.sh` points `~/.config/imsettings/xinputrc` at ibus, so Fedora's
imsettings exports `XMODIFIERS=@im=ibus` and the GTK/Qt IM modules at login. Without it,
ibus runs but terminals like Alacritty never receive Japanese (Mozc) input.

`system/` holds files that are copied or installed rather than stowed (systemd/udev,
Flameshot, WeeChat and newsboat defaults). The newsboat feed list is copied only when
`~/.config/newsboat/urls` doesn't exist, so your own list is never overwritten.
WeeChat's config is copied only when `~/.config/weechat` has none; to save changes back,
copy every `*.conf` except `sec.conf` (encrypted passwords) into `system/weechat/`.

## Wallpaper

`i3/.config/i3/scripts/set_wallpaper.sh` reapplies the last wallpaper (read from `~/.fehbg`) on every login and i3 restart, together with a fresh wallust palette; `DEFAULT` in that script is the fallback when there is none. `random-wallpaper` picks any other image under `~/Pictures/wallpapers` and it stays until the next change. `set_wallpaper.sh <image>` applies a specific one.

Only the default wallpaper (`moonlit-road.jpg`) and `pink-clouds.png` are tracked here. Drop your own images
into `~/Pictures/wallpapers` and `random-wallpaper` will pick them up.

The LightDM login screen follows along: `sync-lightdm` (sudo, run once by `install.sh`) points the greeter at `/usr/share/backgrounds/dotfiles-wallpaper.png` and `/usr/share/themes/Material-Black-Wallust` and leaves both owned by you, so `set_wallpaper.sh` updates the image and accent there on every change without sudo.

## Generated files

These are written by wallust from the templates and are deliberately **not** tracked. To change them, edit the template in `wallust/.config/wallust/templates/`:

- `~/.config/i3/colors.conf`
- `~/.config/i3/scripts/lock.sh`
- `~/.config/rofi/colors-rofi.rasi`
- `~/.config/dunst/dunstrc`
- `~/.cache/wallust/*` (alacritty, polybar, neovim)

## Personal additions

[`personal/`](personal/README.md) is my own layer (apps, AI agents, window rules,
repos), installed only with `--personal`. It uses the same hooks you can use for
yours: extra i3 rules go in
`~/.config/i3/config.d/*.conf` (included at the end of the i3 config), extra
autostart entries in `~/.config/autostart/`, and your feed list in
`~/.config/newsboat/urls`.

## Adding things

- New config: copy it into the matching package (or a new one), add new packages to `STOW_PACKAGES` in `install.sh`, then run `./install.sh --no-packages`.
- New program: add it to `packages/dnf.txt` (or `packages/appimage.txt` for an AppImage, with a desktop entry in `applications/`).
