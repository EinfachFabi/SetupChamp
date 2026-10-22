#!/usr/bin/env bash
#
# SetupChamp – opinionated post-install setup for CachyOS (KDE Plasma 6).
#
# Usage:   ./setupchamp.sh
# Run it as your normal user from inside a running Plasma session (e.g. Konsole).
# sudo is used where root privileges are required.

set -Eeuo pipefail

readonly SCRIPT_NAME=${0##*/}
readonly LINUTIL_REPO="https://github.com/ChrisTitusTech/linutil.git"
readonly LINUTIL_SCRIPTS=(alacritty-setup.sh mybash-setup.sh fastfetch-setup.sh)
readonly HANABI_WALLPAPER="/usr/share/wallpapers/Next" # "Hanabi" = Plasma 6.8 default wallpaper
readonly UI_LANG="en_US.UTF-8"
readonly FORMAT_LANG="de_DE.UTF-8"
readonly FORMAT_CATEGORIES=(LC_ADDRESS LC_MEASUREMENT LC_MONETARY LC_NAME LC_NUMERIC LC_PAPER LC_TELEPHONE LC_TIME)
readonly PACKAGES=(brave-bin btop bat yay ncdu git curl)
readonly ALACRITTY_FONT_SIZE="13.0"
readonly PANEL_HEIGHT=36

WORKDIR=''
SUDO_KEEPALIVE_PID=''
BRAVE_DESKTOP='brave-browser.desktop'
ALACRITTY_DESKTOP='Alacritty.desktop'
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
  local -a args=(--file "$file") group_list=()
  IFS='/' read -r -a group_list <<<"$groups"
  for g in "${group_list[@]}"; do args+=(--group "$g"); done
  kwriteconfig6 "${args[@]}" --key "$key" -- "$value"
}

# toml_set <file> <section> <key> <value>
# Sets key=value inside [section]; replaces an existing key or inserts it.
toml_set() {
  local file=$1 section=$2 key=$3 value=$4 tmp
  tmp=$(mktemp)
  awk -v sec="[$section]" -v key="$key" -v val="$value" '
    function header(s,   l) { l = s; gsub(/[[:space:]]/, "", l); return (l ~ /^\[.*\]$/) ? l : "" }
    function is_key(s) { return s ~ ("^[[:space:]]*" key "[[:space:]]*=") }
    # Pass 1: does the section exist, and does it already contain the key?
    NR == FNR {
      h = header($0)
      if (h != "") { insec = (h == sec); if (insec) has_sec = 1 }
      else if (insec && is_key($0)) has_key = 1
      next
    }
    # Pass 2: rewrite
    FNR == 1 { insec = 0 }
    {
      h = header($0)
      if (h != "") {
        insec = (h == sec); print
        if (insec && !has_key) print key " = " val
        next
      }
      if (insec && is_key($0)) { if (!done) print key " = " val; done = 1; next }
      print
    }
    END { if (!has_sec) printf "\n%s\n%s = %s\n", sec, key, val }
  ' "$file" "$file" >"$tmp"
  cat "$tmp" >"$file"
  rm -f "$tmp"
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
  ok "Packages installed (Brave launcher: $BRAVE_DESKTOP)"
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
# linutil (Chris Titus Tech): Alacritty, Bash Prompt, Fastfetch
# --------------------------------------------------------------------------

linutil_results_ok() {
  command -v alacritty >/dev/null 2>&1 &&
    [[ -f $HOME/.config/alacritty/alacritty.toml ]] &&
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
  step "Installing Alacritty, Chris Titus Bash prompt and Fastfetch via linutil scripts"
  run_linutil_scripts || die "linutil scripts failed."
  linutil_results_ok || die "Alacritty / Bash prompt / Fastfetch setup is incomplete."
  ok "linutil tasks completed"
}

configure_alacritty() {
  step "Configuring Alacritty (maximized, font size ${ALACRITTY_FONT_SIZE%.0})"
  local cfg="$HOME/.config/alacritty/alacritty.toml"
  # linutil ships nordic.toml, but CTT's alacritty.toml imports active-theme.toml (dwm-titus only).
  sed -i \
    -e 's|active-theme\.toml|nordic.toml|' \
    -e '/^[[:space:]]*working_directory[[:space:]]*=[[:space:]]*"None"/d' \
    "$cfg"
  toml_set "$cfg" window startup_mode '"Maximized"'
  toml_set "$cfg" font size "$ALACRITTY_FONT_SIZE"
  ok "Alacritty config updated: $cfg"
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
  step "Creating ~/Github"
  mkdir -p "$HOME/Github"
  ok "$HOME/Github"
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
  step "Panel: top, not floating, height ${PANEL_HEIGHT}, pager next to the start button, Brave + Alacritty pinned"
  local js out
  js=$(cat <<EOF
var braveLauncher = "applications:${BRAVE_DESKTOP}";
var alacrittyLauncher = "applications:${ALACRITTY_DESKTOP}";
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
launchers = launchers.filter(function (x) {
  var s = x.toLowerCase();
  return x && s.indexOf("brave") === -1 && s.indexOf("alacritty") === -1 && s.indexOf("firefox") === -1;
});
launchers.unshift(braveLauncher, alacrittyLauncher);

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

  # Meta+Return: Alacritty
  kset "$f" "services/$ALACRITTY_DESKTOP" _launch "Meta+Return"
  ok "Meta+Return   -> Alacritty"

  # Meta+B: Brave (Plasma 6.8 binds Meta+B to "Switch Power Profile" by default)
  kset "$f" org_kde_powerdevil powerProfile $'Battery,Battery\tMeta+B,Switch Power Profile'
  kset "$f" "services/$BRAVE_DESKTOP" _launch "Meta+B"
  ok "Meta+B        -> Brave"
  info "Shortcuts become active after logging out and back in."
}

# --------------------------------------------------------------------------
# Main
# --------------------------------------------------------------------------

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
  configure_locale
  setup_linutil
  configure_alacritty
  configure_bash
  create_github_dir
  configure_virtual_desktops
  configure_panel
  configure_wallpaper
  configure_shortcuts
  install_bashrc_support
  summary
}

main "$@"
