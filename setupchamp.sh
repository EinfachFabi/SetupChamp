#!/usr/bin/env bash
#
# SetupChamp – opinionated post-install setup for CachyOS (KDE Plasma 6).
#
# Usage:   ./setupchamp.sh
# Run it as your normal user from inside a running Plasma session (e.g. Konsole).
# sudo is used where root privileges are required.

set -Eeuo pipefail

readonly SCRIPT_NAME=${0##*/}
readonly SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
readonly LINUTIL_REPO="https://github.com/ChrisTitusTech/linutil.git"
readonly LINUTIL_SCRIPTS=(mybash-setup.sh fastfetch-setup.sh)
readonly HANABI_WALLPAPER="/usr/share/wallpapers/Next" # "Hanabi" = Plasma 6.8 default wallpaper
readonly UI_LANG="en_US.UTF-8"
readonly FORMAT_LANG="de_DE.UTF-8"
readonly FORMAT_CATEGORIES=(LC_ADDRESS LC_MEASUREMENT LC_MONETARY LC_NAME LC_NUMERIC LC_PAPER LC_TELEPHONE LC_TIME)
readonly PACKAGES=(brave-bin btop bat yay ncdu git curl tealdeer kitty)
readonly TRILIUM_AUR_PKG="triliumnext-bin"
readonly PANEL_HEIGHT=36
readonly AC_DIM_SEC=600   # 10 min before dimming on AC
readonly AC_OFF_SEC=1200  # 20 min before turning display off on AC
readonly BAT_DIM_SEC=300  # 5 min before dimming on battery
readonly BAT_OFF_SEC=600  # 10 min before turning display off on battery

# Chrome Web Store extension IDs for Brave
readonly EXT_BITWARDEN="nngceckbapebfimnlniiiahkandclblb"
readonly EXT_DARKREADER="eimadpbcbfnmbkopoojfekhnkhdbieeh"

WORKDIR=''
SUDO_KEEPALIVE_PID=''
BRAVE_DESKTOP='brave-browser.desktop'
KITTY_DESKTOP='kitty.desktop'
KWRITE_DESKTOP='org.kde.kwrite.desktop'
TRILIUM_DESKTOP='triliumnext.desktop'
declare -a WARNINGS=()

# --------------------------------------------------------------------------
# Helpers
# --------------------------------------------------------------------------

c_reset=$'\033[0m'; c_blue=$'\033[1;34m'; c_green=$'\033[1;32m'; c_yellow=$'\033[1;33m'; c_red=$'\033[1;31m'

step()  { printf '\n%s==>%s %s\n' "$c_blue" "$c_reset" "$*"; }
info()  { printf '    %s\n' "$*"; }
ok()    { printf '    %s✔%s %s\n' "$c_green" "$c_reset" "$*"; }
warn()  { printf '    %s!%s %s\n' "$c_yellow" "$c_reset" "$*" >&2; WARNINGS+=("$*"); }
die()   { printf '%s%s: error:%s %s\n' "$c_red" "$SCRIPT_NAME" "$c_reset" "$*" >&2; exit 1; }

confirm() { # confirm "Question" [default y|n]
  local answer default=${2:-n} hint='[y/N]'
  [[ $default == y ]] && hint='[Y/n]'
  read -r -p "    $1 $hint " answer || answer=''
  answer=${answer:-$default}
  [[ $answer =~ ^[Yy]([Ee][Ss])?$ ]]
}

cleanup() {
  if [[ -n $SUDO_KEEPALIVE_PID ]]; then kill "$SUDO_KEEPALIVE_PID" 2>/dev/null || true; fi
  if [[ -n $WORKDIR && -d $WORKDIR ]]; then rm -rf "$WORKDIR"; fi
}
trap cleanup EXIT
trap 'die "Command failed on line $LINENO: $BASH_COMMAND"' ERR

kset() { # kset <file> <group>[/<subgroup>...] <key> <value>
  local file=$1 groups=$2 key=$3 value=$4 g
  local -a args=(--file "$file" --notify) group_list=()
  IFS='/' read -r -a group_list <<<"$groups"
  for g in "${group_list[@]}"; do args+=(--group "$g"); done
  kwriteconfig6 "${args[@]}" --key "$key" -- "$value"
}

# --------------------------------------------------------------------------
# Pre-flight checks
# --------------------------------------------------------------------------

preflight() {
  step "Pre-flight checks"
  (( EUID != 0 )) || die "Do not run SetupChamp as root. Run it as your normal user (sudo is used when needed)."

  [[ -r /etc/os-release ]] || die "/etc/os-release not found."
  # shellcheck disable=SC1091
  local os_id; os_id=$(. /etc/os-release && printf '%s' "${ID:-}")
  [[ $os_id == cachyos ]] || die "SetupChamp is made exclusively for CachyOS (detected: '${os_id:-unknown}')."
  ok "CachyOS detected"

  [[ ${XDG_CURRENT_DESKTOP:-} == *KDE* ]] ||
    die "Please run SetupChamp from inside a KDE Plasma session (e.g. in Konsole)."
  [[ -n ${DBUS_SESSION_BUS_ADDRESS:-} ]] || die "No D-Bus session found – start SetupChamp from your Plasma desktop."
  local tool
  for tool in kwriteconfig6 qdbus6 busctl plasma-apply-wallpaperimage sudo; do
    command -v "$tool" >/dev/null 2>&1 || die "Required tool '$tool' is missing."
  done
  ok "KDE Plasma session detected"

  [[ -t 0 && -t 1 ]] || die "SetupChamp needs an interactive terminal (linutil is a TUI)."

  curl -fsSI --max-time 10 https://github.com >/dev/null 2>&1 || die "No internet connection (github.com unreachable)."
  ok "Internet connection available"

  info "Asking for your sudo password once..."
  sudo -v || die "sudo authentication failed."
  ( trap - ERR; set +e
    while kill -0 "$$" 2>/dev/null; do sudo -n true 2>/dev/null; sleep 50; done ) &
  SUDO_KEEPALIVE_PID=$!
  ok "sudo ready"

  WORKDIR=$(mktemp -d -t setupchamp.XXXXXX)
}

# --------------------------------------------------------------------------
# System & packages
# --------------------------------------------------------------------------

update_system() {
  step "Updating the system (pacman -Syu)"
  sudo pacman -Syu --noconfirm
  ok "System is up to date"
}

install_packages() {
  step "Installing packages: ${PACKAGES[*]}"
  sudo pacman -S --needed --noconfirm "${PACKAGES[@]}"

  local f
  if [[ ! -f /usr/share/applications/$BRAVE_DESKTOP ]]; then
    f=$(find /usr/share/applications -maxdepth 1 -iname 'brave*.desktop' -printf '%f\n' 2>/dev/null | head -n 1)
    [[ -n $f ]] && BRAVE_DESKTOP=$f || warn "Brave desktop file not found."
  fi
  # Pre-populate tealdeer's local tldr cache so `tldr` works immediately.
  if command -v tldr >/dev/null 2>&1; then
    tldr --update >/dev/null 2>&1 || true
  fi
  ok "Packages installed (Brave launcher: $BRAVE_DESKTOP)"
}

install_trilium() {
  step "Installing latest Trilium Notes ($TRILIUM_AUR_PKG via yay)"
  if yay -S --needed --noconfirm "$TRILIUM_AUR_PKG"; then
    local f
    if [[ ! -f /usr/share/applications/$TRILIUM_DESKTOP ]]; then
      f=$(find /usr/share/applications -maxdepth 1 -iname '*trilium*.desktop' -printf '%f\n' 2>/dev/null | head -n 1)
      [[ -n $f ]] && TRILIUM_DESKTOP=$f || warn "Trilium desktop file not found."
    fi
    ok "Trilium Notes installed (launcher: $TRILIUM_DESKTOP)"
  else
    warn "Could not install $TRILIUM_AUR_PKG."
  fi
}

configure_brave() {
  step "Configuring Brave (debloat, extensions, bookmarks bar + GitHub link)"
  local policy_dir="/etc/brave/policies/managed"
  local policy_file="$policy_dir/setupchamp.json"

  # Write managed Brave policy to remove bloat, show the bookmarks bar,
  # and auto-install + pin Bitwarden and Dark Reader to the toolbar.
  sudo mkdir -p "$policy_dir"
  sudo tee "$policy_file" >/dev/null <<EOF
{
  "BraveRewardsDisabled": true,
  "BraveWalletDisabled": true,
  "BraveVPNDisabled": true,
  "BraveAIChatEnabled": false,
  "BraveNewsDisabled": true,
  "BraveTalkDisabled": true,
  "BraveP3AEnabled": false,
  "BraveStatsPingEnabled": false,
  "BraveWebDiscoveryEnabled": false,
  "PasswordManagerEnabled": false,
  "BookmarkBarEnabled": true,
  "ExtensionSettings": {
    "${EXT_BITWARDEN}": {
      "installation_mode": "normal_installed",
      "update_url": "https://clients2.google.com/service/update2/crx",
      "toolbar_pin": "force_pinned"
    },
    "${EXT_DARKREADER}": {
      "installation_mode": "normal_installed",
      "update_url": "https://clients2.google.com/service/update2/crx",
      "toolbar_pin": "force_pinned"
    }
  }
}
EOF
  ok "Brave policy written: $policy_file"

  # Add GitHub directly to the default profile's bookmarks bar.
  local profile_dir="$HOME/.config/BraveSoftware/Brave-Browser/Default"
  local bookmarks_file="$profile_dir/Bookmarks"
  mkdir -p "$profile_dir"

  if [[ ! -f $bookmarks_file ]]; then
    cat >"$bookmarks_file" <<'EOF'
{
  "roots": {
    "bookmark_bar": {
      "children": [
        {
          "date_added": "13300000000000000",
          "guid": "00000000-0000-4000-a000-000000000001",
          "id": "5",
          "name": "GitHub",
          "type": "url",
          "url": "https://github.com/"
        }
      ],
      "date_added": "13300000000000000",
      "date_modified": "13300000000000000",
      "guid": "0bc5d13f-2cba-5d74-951f-3f233fe6c908",
      "id": "1",
      "name": "Bookmarks",
      "type": "folder"
    },
    "other": {
      "children": [],
      "date_added": "13300000000000000",
      "date_modified": "0",
      "guid": "82b081ec-3dd3-529c-8475-ab6c344590dd",
      "id": "2",
      "name": "Other Bookmarks",
      "type": "folder"
    },
    "synced": {
      "children": [],
      "date_added": "13300000000000000",
      "date_modified": "0",
      "guid": "4cf2e351-0e85-532b-bb37-df045d8f8d0f",
      "id": "3",
      "name": "Mobile Bookmarks",
      "type": "folder"
    }
  },
  "version": 1
}
EOF
    ok "GitHub bookmark added to Brave bookmarks bar"
  elif ! grep -q 'https://github.com' "$bookmarks_file"; then
    if command -v python3 >/dev/null 2>&1; then
      python3 - "$bookmarks_file" <<'PY'
import json, sys, uuid

path = sys.argv[1]
with open(path, "r", encoding="utf-8") as f:
    data = json.load(f)

bar = data.setdefault("roots", {}).setdefault("bookmark_bar", {})
children = bar.setdefault("children", [])
children.append({
    "date_added": "13300000000000000",
    "guid": str(uuid.uuid4()),
    "id": str(len(children) + 100),
    "name": "GitHub",
    "type": "url",
    "url": "https://github.com/",
})
data.pop("checksum", None)

with open(path, "w", encoding="utf-8") as f:
    json.dump(data, f, indent=2)
PY
      ok "GitHub bookmark appended to existing Brave bookmarks"
    else
      warn "Brave Bookmarks file already exists and python3 is unavailable – skipping GitHub bookmark."
    fi
  else
    ok "GitHub bookmark already present in Brave"
  fi

  # Set Brave as the default web browser (XDG + KDE).
  if command -v xdg-settings >/dev/null 2>&1; then
    xdg-settings set default-web-browser "$BRAVE_DESKTOP" 2>/dev/null || true
  fi
  kset kdeglobals General BrowserApplication "$BRAVE_DESKTOP"
  ok "Brave set as default browser"
}

# --------------------------------------------------------------------------
# Locale: English UI, German formats
# --------------------------------------------------------------------------

configure_locale() {
  step "Locale: English language, German formats (time, numbers, currency, ...)"
  local loc changed=0
  for loc in "$UI_LANG" "$FORMAT_LANG"; do
    if ! grep -qE "^${loc//./\\.} UTF-8" /etc/locale.gen; then
      if grep -qE "^#[[:space:]]*${loc//./\\.} UTF-8" /etc/locale.gen; then
        sudo sed -i -E "s/^#[[:space:]]*(${loc//./\\.} UTF-8)/\1/" /etc/locale.gen
      else
        printf '%s UTF-8\n' "$loc" | sudo tee -a /etc/locale.gen >/dev/null
      fi
      changed=1
    fi
  done
  if (( changed )) || ! locale -a 2>/dev/null | grep -qi '^de_DE\.utf8$'; then
    sudo locale-gen
  fi

  local -a assignments=("LANG=$UI_LANG")
  local cat
  for cat in "${FORMAT_CATEGORIES[@]}"; do assignments+=("$cat=$FORMAT_LANG"); done
  sudo localectl set-locale "${assignments[@]}"
  ok "System locale: ${assignments[*]}"

  # Plasma's own region settings (System Settings > Region & Language)
  kset plasma-localerc Formats LANG "$UI_LANG"
  for cat in "${FORMAT_CATEGORIES[@]}"; do kset plasma-localerc Formats "$cat" "$FORMAT_LANG"; done
  kset plasma-localerc Translations LANGUAGE "en_US"
  ok "Plasma region settings written"
}

# --------------------------------------------------------------------------
# linutil (Chris Titus Tech): Bash Prompt, Fastfetch
# --------------------------------------------------------------------------

linutil_results_ok() {
  [[ -f $HOME/.local/share/mybash/.bashrc ]] &&
    command -v starship >/dev/null 2>&1 &&
    command -v fastfetch >/dev/null 2>&1 &&
    [[ -f $HOME/.config/fastfetch/config.jsonc ]]
}

run_linutil_scripts() {
  # Run the linutil scripts directly in this terminal (no linutil TUI).
  local repo="$WORKDIR/linutil-src" dir script
  info "Cloning linutil scripts..."
  git clone --quiet --depth 1 "$LINUTIL_REPO" "$repo" || return 1
  dir="$repo/core/tabs/applications-setup"
  for script in "${LINUTIL_SCRIPTS[@]}"; do
    [[ -f $dir/$script ]] || { warn "linutil script not found: $script"; return 1; }
    info "Running linutil script: $script"
    # SHELL=bash so the Fastfetch script configures ~/.bashrc (CachyOS defaults to fish).
    ( cd "$dir" && SHELL=/usr/bin/bash sh "./$script" ) || return 1
  done
}

setup_linutil() {
  step "Installing Chris Titus Bash prompt and Fastfetch via linutil scripts"
  run_linutil_scripts || die "linutil scripts failed."
  linutil_results_ok || die "Bash prompt / Fastfetch setup is incomplete."
  ok "linutil tasks completed"
}

configure_kitty() {
  step "Configuring Kitty (Nord theme, blur, splits, default KDE terminal)"
  local cfg_dir="$HOME/.config/kitty"
  local cfg="$cfg_dir/kitty.conf"
  mkdir -p "$cfg_dir"
  if [[ -f $cfg && ! -f ${cfg}.bak ]]; then
    cp "$cfg" "${cfg}.bak"
  fi
  cat >"$cfg" <<'EOF'
# Kitty config – angeglichen an Alacritty (Nord-Theme, ohne Rahmen, Blur, Splits)

# --- Schriftart (wie Alacritty) ---
font_family      family="MesloLGS Nerd Font Mono" style=Regular
bold_font        family="MesloLGS Nerd Font Mono" style=Bold
italic_font      family="MesloLGS Nerd Font Mono" style=Italic
bold_italic_font family="MesloLGS Nerd Font Mono" style="Bold Italic"
font_size        11.0

# --- Fenster, Transparenz & Blur ---
hide_window_decorations yes
background_opacity      0.9
background_blur         32
window_padding_width    10
confirm_os_window_close 0
enable_audio_bell       no

# --- Cursor (wie Alacritty) ---
cursor_shape          beam
cursor_blink_interval 0

# --- Shell (wie Alacritty) ---
shell /bin/bash -l

# --- Farben (aus ~/.config/alacritty/active-theme.toml – Nord) ---
background            #2E3440
foreground            #D8DEE9
cursor                #81A1C1
cursor_text_color     #2E3440
selection_background  #4C566A
selection_foreground  #ECEFF4

# Normal colors
color0  #3B4252
color1  #BF616A
color2  #A3BE8C
color3  #EBCB8B
color4  #81A1C1
color5  #B48EAD
color6  #88C0D0
color7  #E5E9F0

# Bright colors
color8  #4C566A
color9  #BF616A
color10 #A3BE8C
color11 #EBCB8B
color12 #81A1C1
color13 #B48EAD
color14 #8FBCBB
color15 #ECEFF4

# --- Splits & dezente Trennlinien ---
enabled_layouts       splits,stack
draw_minimal_borders  yes
window_border_width   1pt
active_border_color   #81A1C1
inactive_border_color #3B4252

# --- Tab-Leiste (nur sichtbar ab 2 Tabs, im Nord-Look) ---
tab_bar_min_tabs      2
tab_bar_style         powerline
active_tab_foreground   #2E3440
active_tab_background   #81A1C1
inactive_tab_foreground #D8DEE9
inactive_tab_background #3B4252

# --- Split-Shortcuts ---
# Split nach rechts (vertikale Teilung) im aktuellen Ordner
map ctrl+shift+r launch --location=vsplit --cwd=current
# Split nach unten (horizontale Teilung) im aktuellen Ordner
map ctrl+shift+d launch --location=hsplit --cwd=current
# Split schließen (alternativ Strg+d / exit)
map ctrl+shift+w close_window

# Zwischen Splits wechseln mit Alt + Pfeiltasten
map alt+left  neighboring_window left
map alt+right neighboring_window right
map alt+up    neighboring_window up
map alt+down  neighboring_window down

# Aktuellen Split kurzzeitig auf Vollbild zoomen / zurück
map ctrl+shift+z toggle_layout stack

# Terminal inkl. Scrollback komplett leeren (ohne "clear" tippen)
map ctrl+shift+k clear_terminal to_cursor active
EOF
  ok "Kitty config written: $cfg"

  # Set Kitty as the default terminal emulator in KDE.
  kset kdeglobals General TerminalApplication kitty
  kset kdeglobals General TerminalService "$KITTY_DESKTOP"
  ok "Kitty set as default KDE terminal"
}

configure_bash() {
  step "Configuring Bash (Chris Titus prompt, fastfetch, cat -> bat)"
  local mybash="$HOME/.local/share/mybash/.bashrc"
  # Replace linutil's symlink with a small wrapper so our additions survive mybash updates.
  rm -f "$HOME/.bashrc"
  cat >"$HOME/.bashrc" <<'EOF'
# ~/.bashrc – generated by SetupChamp

# Chris Titus Tech "mybash" (installed via linutil; includes starship prompt and fastfetch)
if [ -f "$HOME/.local/share/mybash/.bashrc" ]; then
	. "$HOME/.local/share/mybash/.bashrc"
fi

# SetupChamp additions
alias cat='bat --paging=never'
EOF
  [[ -f $mybash ]] || warn "$mybash not found."
  ok "~/.bashrc written"

  local current_shell
  current_shell=$(getent passwd "$USER" | cut -d: -f7)
  if [[ ${current_shell##*/} != bash ]]; then
    sudo chsh -s /usr/bin/bash "$USER"
    ok "Login shell changed from $current_shell to /usr/bin/bash"
  else
    ok "Login shell is already bash"
  fi
}

create_github_dir() {
  step "Creating ~/github"
  mkdir -p "$HOME/github"
  ok "$HOME/github"
}

install_bashrc_support() {
  # Runs install_bashrc_support() from Chris Titus' mybash .bashrc, which installs the
  # remaining tools the prompt relies on (zoxide, fzf, trash-cli, multitail, tree, bash-completion, ...).
  step "Installing remaining Bash prompt packages (mybash install_bashrc_support)"
  local mybash="$HOME/.local/share/mybash/.bashrc"
  if [[ ! -f $mybash ]]; then
    warn "$mybash not found – skipping install_bashrc_support."
    return 0
  fi
  # Separate, non-strict bash: source the mybash rc quietly, then call the function.
  # stdin stays on the terminal so package manager prompts can be answered.
  if bash -c '
      source "$1" >/dev/null 2>&1 || true
      declare -F install_bashrc_support >/dev/null || exit 127
      install_bashrc_support
    ' _ "$mybash"; then
    ok "install_bashrc_support finished"
  else
    case $? in
      127) warn "install_bashrc_support is not defined in $mybash." ;;
      *)   warn "install_bashrc_support exited with an error." ;;
    esac
  fi
}

# --------------------------------------------------------------------------
# KDE Plasma
# --------------------------------------------------------------------------

configure_virtual_desktops() {
  step "Virtual desktops: 4 desktops in one row"
  local iface=org.kde.KWin.VirtualDesktopManager path=/VirtualDesktopManager count
  if count=$(busctl --user get-property org.kde.KWin "$path" "$iface" count 2>/dev/null | awk '{print $2}') &&
    [[ $count =~ ^[0-9]+$ ]]; then
    while (( count < 4 )); do
      if ! busctl --user call org.kde.KWin "$path" "$iface" createDesktop us "$count" "Desktop $((count + 1))" >/dev/null; then
        warn "Could not create virtual desktop $((count + 1)) via D-Bus – writing kwinrc instead."
        kset kwinrc Desktops Number 4
        break
      fi
      count=$((count + 1))
    done
    busctl --user set-property org.kde.KWin "$path" "$iface" rows u 1 2>/dev/null ||
      kset kwinrc Desktops Rows 1
    ok "KWin now has $count virtual desktops"
  else
    kset kwinrc Desktops Number 4
    kset kwinrc Desktops Rows 1
    warn "KWin D-Bus not reachable – desktops written to kwinrc (active after re-login)."
  fi
}

configure_panel() {
  step "Panel: top, not floating, height ${PANEL_HEIGHT}, Brave + Kitty + KWrite + Trilium pinned, Settings unpinned"
  local -a pinned=("applications:${BRAVE_DESKTOP}" "applications:${KITTY_DESKTOP}")
  [[ -f /usr/share/applications/$KWRITE_DESKTOP ]] && pinned+=("applications:${KWRITE_DESKTOP}")
  [[ -f /usr/share/applications/$TRILIUM_DESKTOP ]] && pinned+=("applications:${TRILIUM_DESKTOP}")

  # Build a JS array literal of the pinned launchers.
  local pinned_js='' item
  for item in "${pinned[@]}"; do
    pinned_js+="${pinned_js:+, }\"$item\""
  done

  local js out
  js=$(cat <<EOF
var pinnedLaunchers = [${pinned_js}];
var kickoffIcon = "";
var launchers = [];
var old = panels();
for (var i = 0; i < old.length; i++) {
  var ws = old[i].widgets();
  for (var j = 0; j < ws.length; j++) {
    var w = ws[j];
    if (w.type === "org.kde.plasma.kickoff" && !kickoffIcon) {
      w.currentConfigGroup = ["General"];
      kickoffIcon = String(w.readConfig("icon", ""));
    }
    if ((w.type === "org.kde.plasma.icontasks" || w.type === "org.kde.plasma.taskmanager") && launchers.length === 0) {
      w.currentConfigGroup = ["General"];
      var l = String(w.readConfig("launchers", ""));
      if (l) launchers = l.split(",");
    }
  }
}
// Remove Firefox, System Settings, and any duplicates of our pinned apps.
launchers = launchers.filter(function (x) {
  var s = x.toLowerCase();
  return x &&
    s.indexOf("brave") === -1 &&
    s.indexOf("kitty") === -1 &&
    s.indexOf("firefox") === -1 &&
    s.indexOf("kwrite") === -1 &&
    s.indexOf("trilium") === -1 &&
    s.indexOf("systemsettings") === -1;
});
launchers = pinnedLaunchers.concat(launchers);

for (var k = 0; k < old.length; k++) old[k].remove();

var panel = new Panel;
panel.location = "top";
panel.floating = false;
panel.height = ${PANEL_HEIGHT};

var kickoff = panel.addWidget("org.kde.plasma.kickoff");
if (kickoffIcon) { kickoff.currentConfigGroup = ["General"]; kickoff.writeConfig("icon", kickoffIcon); }
panel.addWidget("org.kde.plasma.pager");
var tasks = panel.addWidget("org.kde.plasma.icontasks");
tasks.currentConfigGroup = ["General"];
tasks.writeConfig("launchers", launchers.join(","));
panel.addWidget("org.kde.plasma.marginsseparator");
panel.addWidget("org.kde.plasma.systemtray");
panel.addWidget("org.kde.plasma.digitalclock");
panel.addWidget("org.kde.plasma.showdesktop");
print("panel=" + panel.id + " location=" + panel.location + " floating=" + panel.floating);
EOF
  )
  if out=$(qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "$js" 2>&1); then
    ok "Panel recreated (${out//$'\n'/ })"
  else
    warn "Could not configure the panel: $out"
  fi
}

configure_kwin_effects() {
  step "KWin effects: enabling Wobbly Windows"
  kset kwinrc Plugins wobblywindowsEnabled true
  qdbus6 org.kde.KWin /KWin reconfigure >/dev/null 2>&1 || true
  ok "Wobbly Windows enabled"
}

configure_mouse() {
  step "Mouse: inverting scroll direction (natural scrolling)"
  # Fallback for X11 / generic mouse config.
  kset kcminputrc Mouse NaturalScroll true

  # Wayland: update every connected mouse (pointer, non-touchpad) via KWin D-Bus
  # and persist each device's libinput entry in kcminputrc.
  local dev devices is_pointer is_touchpad supports_nat vendor product name count=0
  if devices=$(qdbus6 org.kde.KWin /org/kde/KWin/InputDevice \
      org.freedesktop.DBus.Properties.Get org.kde.KWin.InputDeviceManager devicesSysNames 2>/dev/null); then
    for dev in $devices; do
      local path="/org/kde/KWin/InputDevice/$dev"
      local iface="org.kde.KWin.InputDevice"
      is_pointer=$(qdbus6 org.kde.KWin "$path" org.freedesktop.DBus.Properties.Get "$iface" pointer 2>/dev/null || echo false)
      is_touchpad=$(qdbus6 org.kde.KWin "$path" org.freedesktop.DBus.Properties.Get "$iface" touchpad 2>/dev/null || echo false)
      supports_nat=$(qdbus6 org.kde.KWin "$path" org.freedesktop.DBus.Properties.Get "$iface" supportsNaturalScroll 2>/dev/null || echo false)

      if [[ $is_pointer == true && $is_touchpad == false && $supports_nat == true ]]; then
        busctl --user set-property org.kde.KWin "$path" "$iface" naturalScroll b true 2>/dev/null || true
        vendor=$(qdbus6 org.kde.KWin "$path" org.freedesktop.DBus.Properties.Get "$iface" vendor 2>/dev/null || echo "")
        product=$(qdbus6 org.kde.KWin "$path" org.freedesktop.DBus.Properties.Get "$iface" product 2>/dev/null || echo "")
        name=$(qdbus6 org.kde.KWin "$path" org.freedesktop.DBus.Properties.Get "$iface" name 2>/dev/null || echo "")
        if [[ -n $vendor && -n $product && -n $name ]]; then
          kwriteconfig6 --file kcminputrc --notify \
            --group Libinput --group "$vendor" --group "$product" --group "$name" \
            --key NaturalScroll -- true
        fi
        count=$((count + 1))
      fi
    done
  fi

  if (( count > 0 )); then
    ok "Inverted scroll direction enabled for $count mouse device(s)"
  else
    ok "Inverted scroll direction written to kcminputrc (no live Wayland mouse detected)"
  fi
}

configure_power() {
  step "Power management: extending display dim and turn-off timeouts"
  # AC power: dim after 10 min, turn off after 20 min.
  kset powerdevilrc AC/Display DimDisplayWhenIdle true
  kset powerdevilrc AC/Display DimDisplayIdleTimeoutSec "$AC_DIM_SEC"
  kset powerdevilrc AC/Display TurnOffDisplayWhenIdle true
  kset powerdevilrc AC/Display TurnOffDisplayIdleTimeoutSec "$AC_OFF_SEC"

  # Battery power: dim after 5 min, turn off after 10 min.
  kset powerdevilrc Battery/Display DimDisplayWhenIdle true
  kset powerdevilrc Battery/Display DimDisplayIdleTimeoutSec "$BAT_DIM_SEC"
  kset powerdevilrc Battery/Display TurnOffDisplayWhenIdle true
  kset powerdevilrc Battery/Display TurnOffDisplayIdleTimeoutSec "$BAT_OFF_SEC"

  ok "Display timeouts set (AC: dim $((AC_DIM_SEC / 60))m / off $((AC_OFF_SEC / 60))m, Battery: dim $((BAT_DIM_SEC / 60))m / off $((BAT_OFF_SEC / 60))m)"
}

configure_dark_mode() {
  step "Appearance: applying Breeze Dark color scheme"
  if command -v plasma-apply-colorscheme >/dev/null 2>&1 &&
      plasma-apply-colorscheme BreezeDark >/dev/null 2>&1; then
    ok "Color scheme set to Breeze Dark"
  else
    warn "Could not apply Breeze Dark color scheme."
  fi
}

configure_dolphin() {
  step "Dolphin: showing hidden files by default"
  local view_dir="$HOME/.local/share/dolphin/view_properties/global"
  local ts props
  ts=$(date +%Y,%m,%d,%H,%M,%S.%3N)
  props=$(printf '[Dolphin]\nTimestamp=%s\nVersion=4\n\n[Settings]\nHiddenFilesShown=true\n' "$ts")

  # Use one common view style across all folders.
  kset dolphinrc General GlobalViewProps true
  mkdir -p "$view_dir"

  # Write both the .directory fallback and the Plasma 6 xattr metadata.
  printf '%s' "$props" >"$view_dir/.directory"
  if command -v python3 >/dev/null 2>&1; then
    python3 -c 'import os, sys; os.setxattr(sys.argv[1], "user.kde.fm.viewproperties#1", sys.argv[2].encode())' \
      "$view_dir" "$props" 2>/dev/null || true
  elif command -v setfattr >/dev/null 2>&1; then
    setfattr -n 'user.kde.fm.viewproperties#1' -v "$props" "$view_dir" 2>/dev/null || true
  fi
  ok "Dolphin configured to show hidden files"
}

configure_wallpaper() {
  step "Wallpaper: Hanabi"
  if [[ -d $HANABI_WALLPAPER ]] && plasma-apply-wallpaperimage "$HANABI_WALLPAPER" >/dev/null 2>&1; then
    ok "Wallpaper set to Hanabi"
  else
    warn "Could not set the Hanabi wallpaper ($HANABI_WALLPAPER)."
  fi
}

configure_shortcuts() {
  step "Keyboard shortcuts"
  local f=kglobalshortcutsrc n

  # Meta+Q: close window (and free it from the activity switcher)
  kset "$f" kwin "Window Close" $'Meta+Q\tAlt+F4,Alt+F4,Close Window'
  kset "$f" plasmashell "manage activities" "none,Meta+Q,Show Activity Switcher"
  ok "Meta+Q        -> close window"

  # Meta+1..4: switch virtual desktop (and free them from the task manager)
  for n in 1 2 3 4; do
    kset "$f" kwin "Switch to Desktop $n" "Meta+$n"$'\t'"Ctrl+F$n"$'\t'"Meta+F$n,Ctrl+F$n"$'\t'"Meta+F$n,Switch to Desktop $n"
    kset "$f" plasmashell "activate task manager entry $n" "none,Meta+$n,Activate Task Manager Entry $n"
  done
  ok "Meta+1..4     -> switch to desktop 1..4"

  # Meta+Return: Kitty
  kset "$f" "services/$KITTY_DESKTOP" _launch "Meta+Return"
  ok "Meta+Return   -> Kitty"

  # Meta+B: Brave (Plasma 6.8 binds Meta+B to "Switch Power Profile" by default)
  kset "$f" org_kde_powerdevil powerProfile $'Battery,Battery\tMeta+B,Switch Power Profile'
  kset "$f" "services/$BRAVE_DESKTOP" _launch "Meta+B"
  ok "Meta+B        -> Brave"
  info "Shortcuts become active after logging out and back in."
}

# --------------------------------------------------------------------------
# Main
# --------------------------------------------------------------------------

remove_setupchamp_dir() {
  # Remove the cloned SetupChamp repository folder after a successful setup.
  if [[ -d $SCRIPT_DIR && -d $SCRIPT_DIR/.git && -f $SCRIPT_DIR/setupchamp.sh &&
        ${SCRIPT_DIR##*/} == SetupChamp && $SCRIPT_DIR != "$HOME" && $SCRIPT_DIR != / ]]; then
    step "Removing cloned SetupChamp directory ($SCRIPT_DIR)"
    cd "$HOME"
    rm -rf -- "$SCRIPT_DIR"
    ok "Removed $SCRIPT_DIR"
  fi
}

summary() {
  step "Done!"
  if (( ${#WARNINGS[@]} )); then
    printf '\n    %sWarnings:%s\n' "$c_yellow" "$c_reset"
    printf '      - %s\n' "${WARNINGS[@]}"
  fi
  printf '\n    A reboot is required for language, login shell and shortcuts to take effect.\n'
  if confirm "Reboot now?" n; then
    systemctl reboot
  fi
}

main() {
  printf '%sSetupChamp%s – CachyOS post-install setup\n' "$c_green" "$c_reset"
  preflight
  update_system
  install_packages
  install_trilium
  configure_brave
  configure_locale
  setup_linutil
  configure_kitty
  configure_bash
  create_github_dir
  configure_virtual_desktops
  configure_panel
  configure_kwin_effects
  configure_mouse
  configure_power
  configure_dark_mode
  configure_dolphin
  configure_wallpaper
  configure_shortcuts
  install_bashrc_support
  remove_setupchamp_dir
  summary
}

main "$@"
