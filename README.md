# SetupChamp

One-shot post-install setup for **CachyOS (KDE Plasma 6)**. Clone the repo and run the script – that's it.

```bash
git clone https://github.com/EinfachFabi/SetupChamp.git
cd SetupChamp
./setupchamp.sh
```

Run it as your normal user from a terminal inside your Plasma session (e.g. Konsole). Reboot when it's done.

<img width="2552" height="1432" alt="cachy after setup screenshot" src="https://github.com/user-attachments/assets/45ad00fc-9b49-4851-84f7-6dea78716258" />

## Requirements

- CachyOS with KDE Plasma 6 (the script aborts on any other distribution)
- A running Plasma session (D-Bus) and an interactive terminal
- A user with `sudo` rights (do **not** run the script as root)
- Internet connection

## Steps

1. Pre-flight checks (CachyOS, Plasma session, internet, sudo)
2. System update
3. Package installation (`pacman`, `tldr` cache update) & latest Trilium Notes (AUR via `yay`)
4. Brave configuration (default browser, debloat policy, Bitwarden & Dark Reader extensions, bookmarks bar + GitHub link)
5. Locale configuration
6. linutil: Bash Prompt, Fastfetch
7. Kitty (config & default KDE terminal) and Bash tweaks
8. `~/github` folder
9. KDE Plasma tweaks (virtual desktops, panel, Wobbly Windows, mouse scroll inversion, power timeouts, Breeze Dark, Dolphin hidden files, wallpaper, shortcuts)
10. Remaining Bash prompt packages (`install_bashrc_support`)
11. Cleanup of the cloned `SetupChamp` directory, summary with warnings and optional reboot

## What it does

| Area | Result |
|------|--------|
| System | `pacman -Syu` |
| Packages | `brave-bin`, `btop`, `bat`, `yay`, `ncdu`, `tealdeer` (`tldr`), `kitty` (plus `git`, `curl`) and latest **Trilium Notes** (`triliumnext-bin` via `yay`) |
| Brave | Set as **default browser**; debloated via managed policy (Rewards, Wallet, VPN, Leo AI, News, Talk, telemetry, built-in password manager disabled); **Bitwarden** & **Dark Reader** installed and pinned to the toolbar; bookmarks bar enabled with a **GitHub** link |
| Locale | English UI (`LANG=en_US.UTF-8`), German formats for time, numbers, currency, units, paper, ... (`de_DE.UTF-8`) – system-wide and in Plasma |
| linutil (Chris Titus Tech) | Runs the linutil scripts directly in the terminal (no TUI) for **Bash Prompt** (mybash + starship + Meslo Nerd Font) and **Fastfetch** |
| Bash prompt packages | Runs `install_bashrc_support` from the mybash `.bashrc` at the end (zoxide, fzf, trash-cli, multitail, tree, bash-completion, …) |
| Kitty | Nord theme, `MesloLGS Nerd Font Mono` (size **11**), borderless with blur & 0.9 opacity, splits & powerline tab bar (`~/.config/kitty/kitty.conf`), set as **default KDE terminal** |
| Bash | Login shell set to bash, Chris Titus prompt with fastfetch, `alias cat='bat --paging=never'` |
| Folders | `~/github` |
| Panel | At the **top**, **not floating**, height **36**; layout: Start · Virtual desktops (pager) · Task manager (**Brave**, **Kitty**, **KWrite**, **Trilium Notes** pinned; Firefox & System Settings unpinned) · Tray · Clock |
| Virtual desktops | 4 desktops in one row |
| Desktop effects | **Wobbly Windows** enabled |
| Appearance | **Breeze Dark** color scheme |
| Dolphin | Shows **hidden files** by default across all folders |
| Mouse | Inverted scroll direction (natural scrolling) enabled |
| Power management | Extended display timeouts (AC: dim 10 min / off 20 min; Battery: dim 5 min / off 10 min) |
| Wallpaper | Hanabi (Plasma 6.8 default, `/usr/share/wallpapers/Next`) |
| Cleanup | Removes the cloned `SetupChamp` folder after a successful run |

### Shortcuts

| Shortcut | Action |
|----------|--------|
| `Meta+Q` | Close window |
| `Meta+1` … `Meta+4` | Switch to virtual desktop 1–4 |
| `Meta+Enter` | Kitty |
| `Meta+B` | Brave |

Conflicting Plasma defaults (activity switcher on `Meta+Q`, task manager entries on `Meta+1..4`, power profile on `Meta+B`) are unbound.

### Kitty Splits & Shortcuts

| Shortcut | Action |
|----------|--------|
| `Ctrl+Shift+R` | Split right (vertical split, same working directory) |
| `Ctrl+Shift+D` | Split down (horizontal split, same working directory) |
| `Ctrl+Shift+W` | Close current split (or `Ctrl+D` / `exit`) |
| `Alt+←` / `Alt+→` / `Alt+↑` / `Alt+↓` | Switch between splits |
| `Ctrl+Shift+Z` | Zoom / unzoom current split (toggle stack layout) |
| `Ctrl+Shift+K` | Clear terminal including scrollback |

## Notes

- The linutil scripts (`mybash-setup.sh`, `fastfetch-setup.sh`) are cloned from the linutil repo and run directly in the terminal – the linutil TUI is not opened.
- Brave debloat settings, bookmarks bar and extensions (Bitwarden, Dark Reader) are configured via `/etc/brave/policies/managed/setupchamp.json`; extensions are downloaded automatically on first launch.
- The existing panel(s) are replaced by one new top panel on the primary screen (start-menu icon and remaining pinned apps are kept; Firefox and System Settings are unpinned).
- `~/.bashrc` becomes a small wrapper that sources Chris Titus' mybash (`~/.local/share/mybash/.bashrc`) and adds the SetupChamp aliases.
- Language, login shell and shortcuts take effect after a reboot / re-login.
- An existing `~/.config/kitty/kitty.conf` is backed up once to `~/.config/kitty/kitty.conf.bak`, an existing `~/.bashrc` to `~/.bashrc.bak`.
- After a successful run, the cloned `SetupChamp` directory is removed automatically.
- The script is safe to re-run.
