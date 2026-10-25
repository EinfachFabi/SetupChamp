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
3. Package installation
4. Locale configuration
5. linutil: Alacritty, Bash Prompt, Fastfetch
6. Alacritty and Bash tweaks
7. `~/Github` folder
8. Virtual desktops, panel, wallpaper, shortcuts
9. Summary with warnings and optional reboot

## What it does

| Area | Result |
|------|--------|
| System | `pacman -Syu` |
| Packages | `brave-bin`, `btop`, `bat`, `yay`, `ncdu` (plus `git`, `curl`) |
| Locale | English UI (`LANG=en_US.UTF-8`), German formats for time, numbers, currency, units, paper, ... (`de_DE.UTF-8`) – system-wide and in Plasma |
| linutil (Chris Titus Tech) | Runs the linutil scripts directly in the terminal (no TUI) for **Alacritty**, **Bash Prompt** (mybash + starship + Meslo Nerd Font) and **Fastfetch** |
| Bash prompt packages | Runs `install_bashrc_support` from the mybash `.bashrc` at the end (zoxide, fzf, trash-cli, multitail, tree, bash-completion, …) |
| Alacritty | Chris Titus config, starts **maximized**, font size **13** |
| Bash | Login shell set to bash, Chris Titus prompt with fastfetch, `alias cat='bat --paging=never'` |
| Folders | `~/Github` |
| Panel | At the **top**, **not floating**, height **36**; layout: Start · Virtual desktops (pager) · Task manager (Brave + Alacritty pinned first, Firefox unpinned) · Tray · Clock |
| Virtual desktops | 4 desktops in one row |
| Wallpaper | Hanabi (Plasma 6.8 default, `/usr/share/wallpapers/Next`) |

### Shortcuts

| Shortcut | Action |
|----------|--------|
| `Meta+Q` | Close window |
| `Meta+1` … `Meta+4` | Switch to virtual desktop 1–4 |
| `Meta+Enter` | Alacritty |
| `Meta+B` | Brave |

Conflicting Plasma defaults (activity switcher on `Meta+Q`, task manager entries on `Meta+1..4`, power profile on `Meta+B`) are unbound.

## Notes

- The linutil scripts (`alacritty-setup.sh`, `mybash-setup.sh`, `fastfetch-setup.sh`) are cloned from the linutil repo and run directly in the terminal – the linutil TUI is not opened.
- The existing panel(s) are replaced by one new top panel on the primary screen (pinned apps and the start-menu icon are kept).
- `~/.bashrc` becomes a small wrapper that sources Chris Titus' mybash (`~/.local/share/mybash/.bashrc`) and adds the SetupChamp aliases.
- Language, login shell and shortcuts take effect after a reboot / re-login.
- Existing Alacritty config is backed up by linutil to `~/.config/alacritty-bak`, an existing `~/.bashrc` to `~/.bashrc.bak`.
- The script is safe to re-run.
