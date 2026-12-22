#!/bin/bash

set -eEo pipefail

DOTFILES_DIR="$(pwd)"

# Canonical location hyprsimple manages itself from after install. Migrations,
# hyprsimple-refresh-config.sh and hyprsimple-update.sh all read from here, so
# updates work no matter where the repo was originally cloned.
export HYPRSIMPLE_PATH="$HOME/.local/share/hyprsimple"

echo "======================================"
echo "  Hyprsimple Installation Script"
echo "======================================"
echo ""

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

UNATTENDED=1
SESSION_ENTRY=0
for arg in "$@"; do
  case "$arg" in
  --interactive)
    UNATTENDED=0
    ;;
  --session-entry)
    SESSION_ENTRY=1
    ;;
  -h | --help)
    cat <<'USAGE'
Usage: ./install.sh [--interactive] [--session-entry]

  (no argument)    Install without stopping to confirm. The sudo password is
                   asked for once, at the start, and held for the whole run.
  --interactive    Confirm each package operation, the way pacman does when it
                   is run by hand.
  --session-entry  Add a "Hyprsimple" entry to the login screen. It starts the
                   same config, so this changes the name you pick, not what
                   runs. hyprsimple-session.sh adds or removes it later.
USAGE
    exit 0
    ;;
  *)
    echo -e "${RED}Unknown option: $arg${NC}"
    echo "Run ./install.sh --help for what this takes."
    exit 1
    ;;
  esac
done

# ======================================
#  Logging & error reporting
# ======================================
# Mirror everything to a log so a failed install can be diagnosed afterwards,
# and report the failing command instead of dying silently.

INSTALL_LOG="$HOME/.local/state/hyprsimple/install.log"
mkdir -p "$(dirname "$INSTALL_LOG")"
: >"$INSTALL_LOG"
exec > >(tee -a "$INSTALL_LOG") 2>&1

# Packages that could not be installed, reported together at the end rather
# than scrolling past in the middle of a long install.
FAILED_PACKAGES=()

debug_command() {
  if [[ -x "$HOME/.local/bin/hyprsimple-debug.sh" ]]; then
    echo "$HOME/.local/bin/hyprsimple-debug.sh"
  else
    echo "$DOTFILES_DIR/.local/bin/hyprsimple-debug.sh"
  fi
}

on_error() {
  local exit_code=$?
  local line=$1
  local failed_command=$BASH_COMMAND

  echo ""
  echo -e "${RED}======================================"
  echo "  Installation failed"
  echo -e "======================================${NC}"
  echo ""
  echo -e "${RED}install.sh line $line exited with status $exit_code:${NC}"
  echo "  $failed_command"
  echo ""
  echo "Full log: $INSTALL_LOG"
  echo ""
  echo "To report this, run:"
  echo ""
  echo "  $(debug_command)"
  echo ""
  echo "then attach the link it gives you to a new issue:"
  echo "https://github.com/rizukirr/hyprsimple/issues"
  echo ""
}

trap 'on_error $LINENO' ERR

# Check if running on Arch Linux
if [ ! -f /etc/arch-release ]; then
  echo -e "${RED}This script is designed for Arch Linux only!${NC}"
  exit 1
fi

# ======================================
#  Unattended by default
# ======================================
#
# This install used to stop and wait a dozen times: the sudo password, twice
# for a full upgrade, once for the official package list, and once per package
# for the AUR list, each of them minutes apart, so installing hyprsimple meant
# sitting in front of the machine for the length of it.
#
# It was never a decision. Five package operations in this file already passed
# --noconfirm, including the retry inside install_packages, and four did not.
# The unattended path was the fallback and the interactive one was the default.
#
# --interactive puts the confirmations back for anyone who wants to read what
# pacman is about to replace. It is parsed at the top of this file rather than
# here, because the logging block between the two truncates install.log, and
# --help is exactly what someone runs while looking at a failed install whose
# log the failure message told them to attach.
#
# Passed to every package operation. An empty array expands to nothing, so an
# interactive run is the command that was there before this existed.
CONFIRM=()
if ((UNATTENDED)); then
  CONFIRM=(--noconfirm)
  echo -e "${YELLOW}Installing without confirmations. Pass --interactive to be asked.${NC}"
  echo ""
fi

# ======================================
#  The password, once
# ======================================
#
# sudo forgets after 15 minutes without a sudo call, and a full upgrade or an
# AUR build takes longer than that, so the install asked again partway through
# and then sat waiting. Asked once here instead, and refreshed until this
# script ends.
#
# Failing here rather than at the first sudo several minutes in. A machine with
# no way to authenticate cannot install this, and saying so at the start costs
# nothing.
SUDO_KEEPALIVE_PID=""

stop_sudo_keepalive() {
  [[ -n $SUDO_KEEPALIVE_PID ]] || return 0
  # The recorded pid, never a pattern. `pkill -f` matches the shell that is
  # running this script as readily as the loop it is aimed at.
  kill "$SUDO_KEEPALIVE_PID" 2>/dev/null
  SUDO_KEEPALIVE_PID=""
}
trap stop_sudo_keepalive EXIT

# `sudo -n true` first, so a machine that needs no password is never prompted
# and a cached credential is reused. `sudo -v` reads from the terminal device
# rather than stdin, so this is safe under curl-pipe, where stdin is the
# script.
if ! sudo -n true 2>/dev/null; then
  echo -e "${YELLOW}This install needs sudo. You will be asked once, now.${NC}"
  if ! sudo -v; then
    echo -e "${RED}Could not authenticate with sudo, so nothing was installed.${NC}"
    exit 1
  fi
fi

# Refreshed every 60 seconds. It stops when this script does: the EXIT trap
# kills it, and the kill -0 is the backstop for the case where the trap does
# not run, so a keep-alive can never outlive the install and leave the machine
# authorised.
while true; do
  sleep 60
  kill -0 "$$" 2>/dev/null || exit
  sudo -n true 2>/dev/null || exit
done &
SUDO_KEEPALIVE_PID=$!

# Check for AUR helper
#
# The ladder this used to hold read yay first and then built yay when it found
# neither, so a paru machine was moved onto yay by installing hyprsimple. The
# detection is shared with hyprsimple-update.sh and hyprsimple-plugin
# now, because all three had their own copy of it and all three were wrong the
# same way.
AUR_DETECT="$DOTFILES_DIR/.local/bin/hyprsimple-aur-helper.sh"
if [[ ! -r $AUR_DETECT ]]; then
  echo -e "${RED}Missing $AUR_DETECT, so this clone is incomplete.${NC}"
  echo -e "${RED}Clone hyprsimple again and re-run this installer.${NC}"
  exit 1
fi
# shellcheck source=/dev/null
source "$AUR_DETECT"

# `|| status=$?` rather than reading $? on the next line. An `if` whose
# condition is false and which has no else returns 0, so the status read after
# it is the `if`'s, not the command's.
aur_status=0
AUR_HELPER="$(aur_helper)" || aur_status=$?

if ((aur_status == 2)); then
  # aur_helper has already said which name it could not find.
  echo -e "${RED}Install it, or unset HYPRSIMPLE_AUR_HELPER to use whichever is present.${NC}"
  exit 1
elif ((aur_status != 0)); then
  # Which one to build. yay used to be the only answer and it was never asked,
  # on a machine where the choice belongs to whoever uses it afterwards.
  AUR_BUILD="paru"
  # Two reasons not to ask. An unattended run does not stop for questions, and
  # under curl-pipe stdin is the script itself, so a read there takes the next
  # line of the installer as its answer rather than waiting for a person.
  if [[ -t 0 ]] && ((!UNATTENDED)); then
    read -rp "No AUR helper found. Install which one? [paru/yay] (paru) " reply
    case "${reply,,}" in
    yay) AUR_BUILD="yay" ;;
    paru | "") AUR_BUILD="paru" ;;
    *) echo -e "${YELLOW}Not paru or yay, so installing paru.${NC}" ;;
    esac
  else
    echo -e "${YELLOW}No AUR helper found. Installing paru.${NC}"
    echo -e "${YELLOW}Set HYPRSIMPLE_AUR_HELPER=yay, or pass --interactive to be asked.${NC}"
  fi

  echo -e "${YELLOW}Installing $AUR_BUILD...${NC}"
  # Some distributions carry the helper as a package: CachyOS ships both paru
  # and yay. A package is seconds where a build is a Rust compile, so the
  # repository copy is taken where there is one. pacman -Si failing, or pacman
  # not being there to ask, means the build.
  if pacman -Si "$AUR_BUILD" &>/dev/null; then
    echo -e "${GREEN}$AUR_BUILD is in a repository, so it is installed from there rather than built${NC}"
    sudo pacman -S --needed "${CONFIRM[@]}" "$AUR_BUILD"
  else
    sudo pacman -Syu "${CONFIRM[@]}"
    sudo pacman -S --needed "${CONFIRM[@]}" git base-devel
    # A build directory left behind by an earlier run holds that run's checkout,
    # and reusing it silently builds whatever it happens to contain. Cloning
    # fresh into a directory of our own costs nothing and cannot be a stale or
    # someone else's /tmp/yay.
    AUR_BUILD_DIR="$(mktemp -d)"
    git clone --depth 1 "https://aur.archlinux.org/$AUR_BUILD.git" "$AUR_BUILD_DIR/$AUR_BUILD"
    cd "$AUR_BUILD_DIR/$AUR_BUILD"
    makepkg -si "${CONFIRM[@]}"
    cd "$DOTFILES_DIR"
    rm -rf "$AUR_BUILD_DIR"
  fi
  AUR_HELPER="$AUR_BUILD"
fi

# Per helper, and only when the run is unattended. paru and yay each need
# more than --noconfirm before they stop waiting for a keypress.
AUR_CONFIRM=()
if ((UNATTENDED)); then
  mapfile -t AUR_CONFIRM < <(aur_unattended_flags "$AUR_HELPER")
fi

echo -e "${GREEN}Using AUR helper: $AUR_HELPER${NC}"
echo ""

# ======================================
#  Hardware Detection Functions
# ======================================

# Write a named block of exports into a uwsm env file, replacing one an earlier
# run wrote rather than adding a second.
#
# Both callers were `cat >>`, which is right on a first install and wrong on
# every one after it. Re-running the installer is a documented step: the
# failed-packages message tells you to install the missing ones by hand and
# re-run this script, so a second run is expected rather than unusual. Two runs
# left
#
#   export __GLX_VENDOR_LIBRARY_NAME=nvidia
#   export __GLX_VENDOR_LIBRARY_NAME=nvidia
#
# and a block more on each run after that. uwsm reads the file once at login
# and the last export of a name wins, so nothing breaks visibly, which is
# exactly how it could pile up unnoticed.
#
# theme-switcher.sh already replaces rather than appends for XCURSOR_THEME, and
# says why. This is the same rule for the file the installer owns.
#
# Blocks written before this change carry no markers, so the export names
# inside the new block are stripped from the file as well. Without that a
# second install would leave the old copy sitting above the new one, which is
# the thing being fixed.
set_env_block() {
  local file="$1" name="$2"
  shift 2
  local begin="# >>> hyprsimple $name >>>"
  local end="# <<< hyprsimple $name <<<"

  mkdir -p "$(dirname "$file")"
  touch "$file"

  local names=()
  local line
  for line in "$@"; do
    [[ $line == export\ * ]] || continue
    line=${line#export }
    names+=("${line%%=*}")
  done

  local tmp="$file.hyprsimple.$$"
  awk -v b="$begin" -v e="$end" -v drop="$(printf '%s\n' "${names[@]}")" '
    BEGIN { n = split(drop, want, "\n"); for (i = 1; i <= n; i++) if (want[i] != "") skipname[want[i]] = 1 }
    $0 == b { inblock = 1; next }
    $0 == e { inblock = 0; next }
    inblock { next }
    {
      # A bare export of a name this block owns, left by a run before the
      # markers existed.
      if ($0 ~ /^export [A-Za-z_][A-Za-z0-9_]*=/) {
        split($2, kv, "=")
        if (kv[1] in skipname) next
      }
      print
    }
  ' "$file" >"$tmp"

  {
    printf '\n%s\n' "$begin"
    printf '%s\n' "$@"
    printf '%s\n' "$end"
  } >>"$tmp"

  mv -f "$tmp" "$file"
}

# Hyprland's automatic scale gives a 14 or 15.6 inch 1080p laptop 1.5, which
# leaves the room of a 1280x720 screen. A built-in panel of 1200 lines or fewer
# gets a rule of its own at 1, and every other display stays automatic. The
# first mode the kernel lists is the panel's own.
keep_small_panels_unscaled() {
  local modes mode height output file="$HOME/.config/hypr/monitors.lua"
  for modes in "${HYPRSIMPLE_DRM_DIR:-/sys/class/drm}"/card*-eDP-*/modes; do
    mode=$(head -n 1 "$modes" 2>/dev/null) || continue
    [[ $mode =~ ^[0-9]+x([0-9]+) ]] || continue
    height=${BASH_REMATCH[1]}
    ((height <= 1200)) || continue
    output=$(basename "$(dirname "$modes")")
    output="eDP-${output##*-eDP-}"
    grep -q "^hl.monitor({ output = \"$output\"" "$file" && continue
    # Under the automatic rule, the one uncommented line that sets a scale.
    sed -i "/^hl\.monitor({ output = \"\",/a\\
-- Added by the installer, for this $mode laptop screen:\\
hl.monitor({ output = \"$output\", mode = \"preferred\", position = \"auto\", scale = 1 })" "$file"
    echo -e "${GREEN:-}Laptop screen $output ($mode) set to scale 1${NC:-}"
  done
}

detect_and_install_nvidia() {
  echo -e "${YELLOW}Detecting NVIDIA GPU...${NC}"

  # The predicate answers the yes or no, and the capture below supplies the
  # name and device ID that the rest needs. Asking twice costs a second lspci
  # on NVIDIA machines only, which is nothing in a script that installs a
  # desktop, and it keeps one definition of what counts as an NVIDIA GPU.
  if ! bash "$DOTFILES_DIR/.local/bin/hw-nvidia.sh"; then
    echo -e "${GREEN}No NVIDIA GPU detected, skipping${NC}"
    return 0
  fi
  NVIDIA="$(lspci -nn | grep -i 'nvidia' || true)"

  echo -e "${GREEN}NVIDIA GPU detected: $NVIDIA${NC}"

  # Derive the kernel package base from the running kernel's modules dir
  # (works for stock Arch and custom kernels like linux-cachyos-lts).
  # Overridable so the suite can arrange both answers. A test that can only
  # ever see the kernel this machine is running has only tested one of them,
  # and on a CI runner with no pkgbase file at all it would test neither.
  MODULES_DIR="${HYPRSIMPLE_MODULES_DIR:-/usr/lib/modules}"
  KERNEL_BASE="$(cat "$MODULES_DIR/$(uname -r)/pkgbase" 2>/dev/null || true)"
  if [[ -z $KERNEL_BASE ]]; then
    echo -e "${YELLOW}Could not detect kernel package base; skipping NVIDIA driver install. Install '<kernel>-headers' and an NVIDIA driver manually: https://wiki.archlinux.org/title/NVIDIA${NC}"
    return 0
  fi
  KERNEL_HEADERS="${KERNEL_BASE}-headers"

  # Prefer a prebuilt kernel module if the repos ship one for this kernel
  # (e.g. CachyOS's linux-cachyos-nvidia-open) — avoids a DKMS rebuild and the
  # conflict between nvidia-open-dkms and the prebuilt NVIDIA-MODULE provider.
  NVIDIA_OPEN_PREBUILT=""
  if pacman -Si "${KERNEL_BASE}-nvidia-open" &>/dev/null; then
    NVIDIA_OPEN_PREBUILT="${KERNEL_BASE}-nvidia-open"
  fi

  # The PCI device ID decides. Marketing names follow no pattern, and a card
  # newer than the local PCI database has no name at all. Only display functions
  # (class 03xx) count, not the card's audio or USB ones, and the newest card
  # decides when there are several.
  local device_id
  device_id="$(sed -nE 's/.* \[03[0-9a-f]{2}\]: .*\[10de:([0-9a-f]{4})\].*/\1/p' <<<"$NVIDIA" | sort | tail -1)"
  device_id=$((16#${device_id:-0}))

  # Turing and newer, which the open kernel module supports
  if ((device_id >= 0x1e00)); then
    # The driver stack is kept apart from the additions, because a machine that
    # already has a driver must be given the second without the first.
    if [[ -n $NVIDIA_OPEN_PREBUILT ]]; then
      NVIDIA_DRIVER_PACKAGES=("$NVIDIA_OPEN_PREBUILT" nvidia-utils)
    else
      NVIDIA_DRIVER_PACKAGES=("$KERNEL_HEADERS" nvidia-open-dkms nvidia-utils)
    fi
    # prime-run lives in nvidia-prime, and the FAQ's remedy for the Optimus boot
    # hang is written around having it. Nothing installed it.
    # https://rizukirr.github.io/hyprsimple-web/docs/faq#boot-hangs-with-failed-failed-to-start-load-kernel-modules-then-freezes-after-login-nvidia-hybrid-laptops
    NVIDIA_EXTRA_PACKAGES=(libva-nvidia-driver nvidia-prime)
    NVIDIA_LIB32_PACKAGES=(lib32-nvidia-utils)
    NVIDIA_INSTALLER=(sudo pacman -S --noconfirm)
    GPU_ARCH="turing_plus"
  # Maxwell, Pascal and Volta
  elif ((device_id >= 0x1340)); then
    NVIDIA_DRIVER_PACKAGES=("$KERNEL_HEADERS" nvidia-580xx-dkms nvidia-580xx-utils)
    NVIDIA_EXTRA_PACKAGES=(nvidia-prime)
    NVIDIA_LIB32_PACKAGES=(lib32-nvidia-580xx-utils)
    # The 580xx legacy series is not in any official Arch repository, so
    # installing it with `sudo pacman -S` could never have worked: every GTX
    # 9xx and 10xx machine on stock Arch got three "target not found" failures
    # and nothing else. Some derivatives do ship these in a repo, and an AUR
    # helper prefers the repo copy where one exists, so the helper is the right
    # installer on both.
    NVIDIA_INSTALLER=("$AUR_HELPER" -S --noconfirm)
    GPU_ARCH="maxwell_pascal_volta"
  else
    echo -e "${YELLOW}No compatible NVIDIA driver found. See: https://wiki.archlinux.org/title/NVIDIA${NC}"
    return 0
  fi

  # Distributions built on Arch often ship a working driver already: CachyOS
  # installs one whether or not the machine has an NVIDIA GPU. These packages do
  # not upgrade that, they collide with it. nvidia-580xx-dkms conflicts with
  # NVIDIA-MODULE, which every driver provides, and nvidia-580xx-utils conflicts
  # with nvidia-utils, so on such a machine the transaction cannot resolve at
  # all and --noconfirm turns that into a hard failure. --needed does not help,
  # because the collision is between different package names.
  #
  # A driver that is already there is the distribution's choice and probably
  # matches its kernel better than a guess from a device ID does, so leave
  # it alone and install only what is additive.
  NVIDIA_PACKAGES=("${NVIDIA_EXTRA_PACKAGES[@]}")
  INSTALLED_MODULE="$(pacman -Qq NVIDIA-MODULE 2>/dev/null | head -1)"
  if [[ -n $INSTALLED_MODULE ]]; then
    echo -e "${GREEN}$INSTALLED_MODULE already provides the NVIDIA kernel module, so the driver stack is being left as it is. Installing only ${NVIDIA_EXTRA_PACKAGES[*]}.${NC}"
    echo -e "${YELLOW}If the GPU does not work after this, that driver is the one to change: remove $INSTALLED_MODULE, then re-run ./install.sh to get ${NVIDIA_DRIVER_PACKAGES[*]} instead.${NC}"
  else
    NVIDIA_PACKAGES=("${NVIDIA_DRIVER_PACKAGES[@]}" "${NVIDIA_PACKAGES[@]}")
    # 32-bit OpenGL, which is Steam and wine. Arch ships [multilib] commented
    # out and hyprsimple never edits pacman.conf, so on a stock install these
    # names do not resolve either. Upstream lists them unconditionally because
    # it ships its own pacman.conf with multilib turned on.
    if pacman-conf --repo-list 2>/dev/null | grep -qx multilib; then
      NVIDIA_PACKAGES+=("${NVIDIA_LIB32_PACKAGES[@]}")
    else
      echo -e "${YELLOW}[multilib] is not enabled, so ${NVIDIA_LIB32_PACKAGES[*]} is being skipped. Enable it in /etc/pacman.conf if you want 32-bit OpenGL for Steam or wine.${NC}"
    fi
  fi

  echo -e "${YELLOW}Installing NVIDIA packages: ${NVIDIA_PACKAGES[*]}${NC}"
  install_packages "${NVIDIA_INSTALLER[@]}" -- "${NVIDIA_PACKAGES[@]}"

  # install_packages collects failures into FAILED_PACKAGES and returns 0 either
  # way, so ask what actually landed. Writing the block below with no driver
  # present is worse than writing nothing: __GLX_VENDOR_LIBRARY_NAME=nvidia
  # points GLX at libGLX_nvidia.so.0, and with that file absent every OpenGL
  # application in the next session fails. nvidia-utils is the name to ask for
  # in every case: the legacy nvidia-580xx-utils provides it, and -Qq resolves
  # provides, so one question covers both generations and the driver a
  # distribution installed under some third name.
  if ! pacman -Qq nvidia-utils &>/dev/null; then
    echo -e "${YELLOW}No NVIDIA userspace driver is installed, so the NVIDIA environment variables and the initramfs rebuild are being skipped. Leaving them out keeps OpenGL working. Install the packages listed above by hand, then re-run ./install.sh.${NC}"
    return 0
  fi

  # On a hybrid machine the desktop is rendered by the integrated GPU:
  # aquamarine enumerates every card and starts on the one the firmware booted
  # with, which is the integrated one. Exporting __GLX_VENDOR_LIBRARY_NAME=nvidia
  # on top of that sends every OpenGL application to the discrete card anyway,
  # so frames are rendered on the dGPU and copied back to the iGPU that owns
  # the display, and the dGPU never powers down. Measured on an Optimus laptop
  # with this block in place, glxinfo reported "NVIDIA GeForce RTX 4050 Laptop
  # GPU". With the same three variables unset, "Mesa Intel(R) Graphics
  # (RPL-P)". Choosing the discrete card per application is what prime-run is
  # for.
  #
  # Upstream writes this block on every NVIDIA machine. Here it is written only
  # where the NVIDIA card is the one driving the display.
  #
  # The same two lspci forms migration 1788623900 uses, so the installer and
  # the migration cannot disagree about what this machine is.
  local other_gpu
  other_gpu=$(lspci -D | grep -iE "VGA.*Intel" | head -1 | cut -d' ' -f1 || true)
  [[ -z $other_gpu ]] &&
    other_gpu=$(lspci -D -d ::0300 | grep -i "AMD" | head -1 | cut -d' ' -f1 || true)

  if [[ -n $other_gpu ]]; then
    echo -e "${GREEN}An integrated GPU is present at $other_gpu, so it will drive the desktop and the NVIDIA environment variables are being left out. Setting them would push every OpenGL application onto the discrete card.${NC}"
    echo -e "${GREEN}Run a single program on the NVIDIA GPU with: prime-run <program>${NC}"

    # The card sleeps by itself when nothing uses it, once runtime power
    # management is on for the device. One udev rule turns it on when the
    # driver binds, which is the whole of what CachyOS does: cachyos-settings
    # ships it as 71-nvidia.rules, and supergfxd sets the same sysfs knob from
    # its daemon. Measured on an Intel + RTX 4050 laptop running CachyOS, the
    # card was suspended for 2147 of the first 2349 seconds after boot.
    #
    # Written only where no rule already does this, so a distribution's own
    # rule is left alone and a second run finds this one. The search is for
    # the rule text, not the device's current state, because power/control
    # reads "on" until the driver binds, which on a fresh install is after the
    # reboot this step needs anyway. The directories are overridable so the
    # suite never reads the machine's own rules, and the rule goes into the
    # last one listed.
    #
    # Matched on the vendor and the display class, so the card's HDMI audio
    # function is left alone. Undone on unbind so a driver swap starts from
    # the kernel's default.
    local rule_dirs pm_rule existing
    read -ra rule_dirs <<<"${HYPRSIMPLE_UDEV_RULE_DIRS:-/usr/lib/udev/rules.d /etc/udev/rules.d}"
    pm_rule="${rule_dirs[-1]}/71-hyprsimple-nvidia-pm.rules"
    # `|| true`, because install.sh runs under set -e with pipefail, and a
    # search that finds nothing is grep exiting 1.
    existing=$(grep -lsr 'power/control}="auto"' "${rule_dirs[@]}" | xargs -r grep -ls '0x10de' | head -1) || true
    if [[ -n $existing ]]; then
      echo -e "${GREEN}$existing already turns runtime power management on for the NVIDIA card, so no rule is being written.${NC}"
    elif printf '%s\n' \
      '# Written by hyprsimple. The NVIDIA card sleeps when nothing uses it.' \
      'ACTION=="add|bind", SUBSYSTEM=="pci", DRIVERS=="nvidia", ATTR{vendor}=="0x10de", ATTR{class}=="0x03[0-9]*", TEST=="power/control", ATTR{power/control}="auto"' \
      'ACTION=="remove|unbind", SUBSYSTEM=="pci", DRIVERS=="nvidia", ATTR{vendor}=="0x10de", ATTR{class}=="0x03[0-9]*", TEST=="power/control", ATTR{power/control}="on"' |
      sudo tee "$pm_rule" >/dev/null; then
      echo -e "${GREEN}Wrote $pm_rule, so from the next boot the NVIDIA card sleeps when nothing uses it.${NC}"
    else
      echo -e "${YELLOW}Could not write $pm_rule, so the NVIDIA card stays powered. Re-run ./install.sh, or write the rule by hand.${NC}"
    fi
    echo -e "${GREEN}To force the card off entirely, supergfxctl from the AUR does that. The FAQ says how: https://rizukirr.github.io/hyprsimple-web/docs/faq#does-the-nvidia-gpu-drain-my-battery-hybrid-laptops${NC}"

    echo -e "${GREEN}NVIDIA setup complete (arch: $GPU_ARCH, offload only)${NC}"
    return 0
  fi

  # Append NVIDIA env vars to uwsm/env
  if [[ $GPU_ARCH = "turing_plus" ]]; then
    set_env_block "$HOME/.config/uwsm/env" nvidia \
      "# NVIDIA (Turing+ with GSP firmware) - auto-detected by installer" \
      "export NVD_BACKEND=direct" \
      "export LIBVA_DRIVER_NAME=nvidia" \
      "export __GLX_VENDOR_LIBRARY_NAME=nvidia"
  elif [[ $GPU_ARCH = "maxwell_pascal_volta" ]]; then
    set_env_block "$HOME/.config/uwsm/env" nvidia \
      "# NVIDIA (Maxwell/Pascal/Volta) - auto-detected by installer" \
      "export NVD_BACKEND=egl" \
      "export __GLX_VENDOR_LIBRARY_NAME=nvidia"
  fi

  # Rebuild initramfs
  sudo mkinitcpio -P

  echo -e "${GREEN}NVIDIA setup complete (arch: $GPU_ARCH)${NC}"
}

detect_and_install_vulkan() {
  echo -e "${YELLOW}Detecting Vulkan-compatible GPUs...${NC}"

  declare -A VULKAN_DRIVERS=(
    [Intel]=vulkan-intel
    [AMD]=vulkan-radeon
    [Apple]=vulkan-asahi
  )

  VULKAN_PACKAGES=()
  for vendor in "${!VULKAN_DRIVERS[@]}"; do
    if lspci | grep -iE "(VGA|Display).*$vendor" > /dev/null 2>&1; then
      echo -e "${GREEN}Detected $vendor GPU, adding ${VULKAN_DRIVERS[$vendor]}${NC}"
      VULKAN_PACKAGES+=("${VULKAN_DRIVERS[$vendor]}")
    fi
  done

  if (( ${#VULKAN_PACKAGES[@]} > 0 )); then
    install_packages sudo pacman -S --noconfirm -- "${VULKAN_PACKAGES[@]}"
    echo -e "${GREEN}Vulkan drivers installed${NC}"
  else
    echo -e "${YELLOW}No Vulkan-compatible GPU detected${NC}"
  fi
}

# Hardware video decoding on an Intel GPU.
#
# The installer set up a browser and ffmpeg and no VA-API driver for Intel, so
# on an Intel laptop, and on every hybrid laptop whose desktop runs on the
# integrated GPU, video was decoded on the CPU. Measured with the driver in
# place: Brave, started with no flags, put its decoding on the Intel video
# engine by itself, and libva found the driver with no LIBVA_DRIVER_NAME set.
#
# One driver, intel-media-driver, which covers Broadwell (2014) and newer.
# chwd on CachyOS installs the same package on this class of GPU. An Intel GPU
# older than that decodes video on the CPU: telling the generations apart
# takes a list of device IDs, and the decision on 2026-10-01 was to leave the
# list out rather than maintain it. --needed, so a driver the distribution
# already installed is left alone.
#
# The lspci pattern is the one detect_and_install_vulkan uses for Intel,
# written out a second time here. The two steps agree about whether this
# machine has an Intel GPU for as long as both copies stay the same.
detect_and_install_intel_video() {
  echo -e "${YELLOW}Detecting an Intel GPU for video decoding...${NC}"

  if ! lspci | grep -iE "(VGA|Display).*Intel" >/dev/null 2>&1; then
    echo -e "${GREEN}No Intel GPU detected, skipping${NC}"
    return 0
  fi

  install_packages sudo pacman -S --needed --noconfirm -- intel-media-driver

  # install_packages returns 0 whether or not anything landed, so ask.
  if pacman -Qq intel-media-driver &>/dev/null; then
    echo -e "${GREEN}Intel video decode driver installed, so video is decoded on the GPU${NC}"
  else
    echo -e "${YELLOW}The Intel video decode driver did not install, so video will be decoded on the CPU. It is in the official repositories, so pacman can install intel-media-driver later.${NC}"
  fi
}

# Install packages. Bulk first, because one transaction resolves dependencies
# once. If the bulk install fails, retry one by one so we can name the packages
# that are actually broken instead of leaving the user with a half-configured
# desktop and no idea what went wrong, and so that one unresolvable name does
# not take the rest of its batch down with it.
#
# Usage: install_packages installer... -- package...
# The separator is needed because both halves are variadic. The caller supplies
# --noconfirm in the installer half when the site should run unattended, which
# is how packages.txt keeps prompting while the driver sites do not.
install_packages() {
  local installer=() saw_separator=0
  while (( $# > 0 )); do
    if [[ $1 == "--" ]]; then
      saw_separator=1
      shift
      break
    fi
    installer+=("$1")
    shift
  done

  # Without the separator every argument would be read as part of the installer,
  # leaving no packages, and the function would report success having installed
  # nothing.
  #
  # This exits rather than returning. A `return 1` is swallowed by any caller
  # that wraps the call in a condition, which turns a programming error into a
  # silently skipped install, and the ERR trap never fires there either. Since
  # the trap cannot report the location in that case, name it here.
  if (( ! saw_separator )); then
    echo -e "${RED}install.sh: install_packages was called without a -- separator${NC}" >&2
    echo -e "${RED}  at ${BASH_SOURCE[1]:-?} line ${BASH_LINENO[0]:-?}${NC}" >&2
    exit 1
  fi

  local packages=("$@")
  (( ${#packages[@]} == 0 )) && return 0

  if "${installer[@]}" --needed "${packages[@]}"; then
    return 0
  fi

  echo -e "${YELLOW}Bulk install failed. Retrying individually to identify the cause...${NC}"
  local pkg
  for pkg in "${packages[@]}"; do
    if ! "${installer[@]}" --needed --noconfirm "$pkg" >/dev/null 2>&1; then
      echo -e "${RED}Could not install: $pkg${NC}"
      FAILED_PACKAGES+=("$pkg")
    fi
  done
}

# The same thing, reading its package names from a file.
install_package_list() {
  local list_file="$1"
  shift
  local packages=()

  mapfile -t packages < <(grep -v '^\s*#' "$list_file" | grep -v '^\s*$')
  (( ${#packages[@]} == 0 )) && return 0

  install_packages "$@" -- "${packages[@]}"
}

# Install official packages
echo -e "${YELLOW}Installing official packages...${NC}"
if [ -f "$DOTFILES_DIR/packages.txt" ]; then
  sudo pacman -Syu "${CONFIRM[@]}"
  install_package_list "$DOTFILES_DIR/packages.txt" sudo pacman -S "${CONFIRM[@]}"
else
  echo -e "${RED}packages.txt not found!${NC}"
  exit 1
fi

# Install AUR packages
echo -e "${YELLOW}Installing AUR packages...${NC}"
if [ -f "$DOTFILES_DIR/aur-packages.txt" ]; then
  $AUR_HELPER -Syu "${AUR_CONFIRM[@]}" || true
  install_package_list "$DOTFILES_DIR/aur-packages.txt" "$AUR_HELPER" -S "${AUR_CONFIRM[@]}"
else
  echo -e "${YELLOW}aur-packages.txt not found, skipping AUR packages${NC}"
fi

# Apps save passwords through the D-Bus name org.freedesktop.secrets, and plain
# Arch installs nothing that answers it. pacman -T asks whether an installed
# package provides it, so a machine with kwallet or KeePassXC keeps the one it
# has. D-Bus starts gnome-keyring when an app first asks.
if pacman -T org.freedesktop.secrets >/dev/null; then
  echo -e "${GREEN}A keyring is already installed, so gnome-keyring is not${NC}"
else
  install_packages sudo pacman -S --needed --noconfirm -- gnome-keyring
fi

# ======================================
#  Service & Hardware Setup
# ======================================

setup_bluetooth() {
  echo -e "${YELLOW}Setting up Bluetooth...${NC}"
  if command -v bluetoothctl &>/dev/null; then
    sudo systemctl enable bluetooth.service
    echo -e "${GREEN}Bluetooth enabled${NC}"
  fi
}

setup_network() {
  echo -e "${YELLOW}Setting up Network...${NC}"
  # Prevent boot hanging on network
  sudo systemctl disable systemd-networkd-wait-online.service 2>/dev/null

  # Both overridable so the suite can arrange a machine without resolved without
  # touching this one's DNS.
  local resolv_conf="${HYPRSIMPLE_RESOLV_CONF:-/etc/resolv.conf}"
  local resolved_stub="${HYPRSIMPLE_RESOLVED_STUB:-/run/systemd/resolve/stub-resolv.conf}"

  # This used to repoint /etc/resolv.conf at the stub unconditionally. Nothing
  # here installs or enables systemd-resolved, and when it is not running that
  # path does not exist, so the link dangled and the machine had no DNS at all:
  # not just afterwards, but for the rest of this script, which still has a
  # release tag to fetch and two packages to install. setup-dns.sh already
  # refuses to touch DNS when resolved is not running. This did the more
  # destructive version of the same thing with no check.
  if ! systemctl is-active --quiet systemd-resolved; then
    echo -e "${YELLOW}systemd-resolved is not running, enabling it...${NC}"
    sudo systemctl enable --now systemd-resolved 2>/dev/null || true
  fi

  # A resolv.conf that already names the resolved stub, as the link this makes
  # or as the file NetworkManager writes for it on CachyOS, needs nothing.
  # Linking it again would replace a distribution's file with hyprsimple's
  # link to the same resolver.
  if grep -qs '^nameserver 127\.0\.0\.53' "$resolv_conf"; then
    echo -e "${GREEN}DNS already goes through systemd-resolved, so $resolv_conf is left as it is${NC}"
    return 0
  fi

  # enable --now returns once the unit is active, which is not quite the same
  # moment the stub appears.
  local waited=0
  while [[ ! -e $resolved_stub ]] && (( waited < 30 )); do
    sleep 0.1
    waited=$((waited + 1))
  done

  if [[ -e $resolved_stub ]]; then
    sudo ln -sf "$resolved_stub" "$resolv_conf"
    echo -e "${GREEN}Network configured${NC}"
  else
    echo -e "${YELLOW}systemd-resolved is not running and could not be started, so $resolv_conf is being left alone. Pointing it at a stub that is not there would leave this machine with no DNS.${NC}"
  fi
}

setup_printer() {
  echo -e "${YELLOW}Setting up Printer support...${NC}"
  if pacman -Qi cups &>/dev/null; then
    sudo systemctl enable cups.service
    echo -e "${GREEN}Printer support enabled${NC}"
  fi
}

setup_firewall() {
  echo -e "${YELLOW}Setting up Firewall...${NC}"
  if command -v ufw &>/dev/null; then
    # A firewall that is already on has a posture its owner or distribution
    # chose. CachyOS ships ufw enabled. Only the LocalSend rule is added then,
    # because it is additive and the reason this step exists. No answer from
    # ufw status counts as inactive, which is the path that enables it.
    if sudo ufw status 2>/dev/null | grep -q '^Status: active'; then
      sudo ufw allow 53317/tcp
      sudo ufw allow 53317/udp
      echo -e "${GREEN}ufw is already active, so its policies are left as they are and only the LocalSend port is opened${NC}"
      return 0
    fi
    sudo ufw default deny incoming
    sudo ufw default allow outgoing
    # Allow LocalSend (LAN file sharing)
    sudo ufw allow 53317/tcp
    sudo ufw allow 53317/udp

    # `ufw enable` normally asks
    #
    #   Command may disrupt existing ssh connections. Proceed with operation (y|n)?
    #
    # and --force is exactly what skips that question. Skipping it is right for
    # a local install, where there is no ssh session to disrupt, and wrong when
    # this installer is itself running over one: "deny incoming" blocks the
    # next connection, so the machine becomes unreachable the moment the
    # session ends, and the one warning that would have said so was suppressed.
    #
    # SSH_CONNECTION is set by sshd for the session it serves, so this fires
    # only when the installer is running over the connection it would cut. A
    # local install is unchanged, and nobody's chosen posture is widened: the
    # port is opened only for a machine that is already being reached on it.
    if [[ -n ${SSH_CONNECTION-} ]]; then
      echo -e "${YELLOW}Installing over SSH, so ssh is kept reachable.${NC}"
      echo -e "${YELLOW}Close it later with: sudo ufw delete allow ssh${NC}"
      sudo ufw allow ssh
    fi

    sudo ufw --force enable
    echo -e "${GREEN}Firewall enabled (deny incoming, allow outgoing, LocalSend allowed)${NC}"
  else
    echo -e "${YELLOW}ufw not installed, skipping firewall${NC}"
  fi
}

setup_battery() {
  echo -e "${YELLOW}Detecting battery...${NC}"
  if bash "$DOTFILES_DIR/.local/bin/hw-battery.sh"; then
    echo -e "${GREEN}Battery detected, setting balanced power profile${NC}"
    command -v powerprofilesctl &>/dev/null && powerprofilesctl set balanced
  else
    echo -e "${GREEN}No battery (desktop), setting performance profile${NC}"
    command -v powerprofilesctl &>/dev/null && powerprofilesctl set performance
  fi
}

echo -e "${YELLOW}Setting up services...${NC}"
setup_bluetooth || true
setup_network || true
setup_printer || true
setup_firewall || true
setup_battery || true
echo -e "${GREEN}Service setup complete${NC}"
echo ""

# ======================================
#  Self-install to the canonical path
# ======================================
# hyprsimple-update.sh and every migration read from $HYPRSIMPLE_PATH, so mirror
# this checkout there (including .git, so updates can pull).

# A directory with nothing in it is not somebody's data. A run that failed
# after creating the destination used to wedge every later run behind a message
# telling the user to move aside a directory this installer had made itself.
dir_is_empty() {
  local entry
  for entry in "$1"/* "$1"/.[!.]* "$1"/..?*; do
    [[ -e $entry || -L $entry ]] && return 1
  done
  return 0
}

install_to_canonical_path() {
  if [[ $DOTFILES_DIR = "$HYPRSIMPLE_PATH" ]]; then
    return 0
  fi

  # Asked before anything is touched. This used to sit in the middle of the
  # copy, after the rm -rf below, so answering "no" deleted the install that was
  # already there and then declined to replace it.
  if git -C "$DOTFILES_DIR" rev-parse HEAD &>/dev/null &&
    [[ -n $(git -C "$DOTFILES_DIR" status --porcelain) ]]; then
    echo -e "${YELLOW}Uncommitted changes in $DOTFILES_DIR will not be installed. Installing HEAD.${NC}"
    # Only ask when someone is there to answer. Under curl-pipe, stdin is the
    # script itself, so reading from it would consume the installer.
    if [[ -t 0 ]]; then
      read -rp "Continue and install HEAD? (y/N) " reply
      if [[ ! $reply =~ ^[Yy]$ ]]; then
        echo -e "${RED}Aborted. Commit or stash your changes, then run this again.${NC}"
        return 1
      fi
    fi
  fi

  if [[ -e $HYPRSIMPLE_PATH ]]; then
    if [[ ! -f "$HYPRSIMPLE_PATH/install.sh" ]] && ! dir_is_empty "$HYPRSIMPLE_PATH"; then
      echo -e "${RED}$HYPRSIMPLE_PATH exists but does not look like a hyprsimple checkout.${NC}"
      echo -e "${RED}Move it aside and re-run this installer.${NC}"
      return 1
    fi
    rm -rf "$HYPRSIMPLE_PATH"
  fi

  mkdir -p "$HYPRSIMPLE_PATH"

  # Copy only what git tracks. A bare `cp -a` of the source directory also
  # takes whatever .gitignore excludes: vendored checkouts, build output,
  # scratch files. git archive is an exact, self-maintaining list of tracked
  # content and preserves file modes and symlinks. .git is copied separately
  # because hyprsimple-update needs it to pull.
  # rev-parse HEAD rather than --git-dir: an initialised repository with no
  # commits passes --git-dir but makes `git archive HEAD` exit 128, which would
  # abort the installer under set -e. Testing HEAD covers both "not a repo" and
  # "no commits", and both divert to the plain copy below.
  if git -C "$DOTFILES_DIR" rev-parse HEAD &>/dev/null; then
    git -C "$DOTFILES_DIR" archive HEAD | tar -x -C "$HYPRSIMPLE_PATH"
    cp -a "$DOTFILES_DIR/.git" "$HYPRSIMPLE_PATH/.git"
  else
    # No index to consult, for example a downloaded tarball. Copy everything.
    cp -a "$DOTFILES_DIR/." "$HYPRSIMPLE_PATH/"
  fi

  echo -e "${GREEN}hyprsimple installed to $HYPRSIMPLE_PATH${NC}"
}

# New installs follow release tags rather than the tip of main, so a user who
# never passes an argument to hyprsimple-update only ever sees tagged versions.
# A source checkout on anything other than main is somebody testing a branch,
# and every failure here leaves the install on the branch it already had.
follow_latest_release() {
  [[ -d $HYPRSIMPLE_PATH/.git ]] || return 0

  local branch
  branch=$(git -C "$HYPRSIMPLE_PATH" symbolic-ref --quiet --short HEAD) || return 0
  [[ $branch == main ]] || return 0

  local tag
  tag=$(git -C "$HYPRSIMPLE_PATH" ls-remote --tags origin 2>/dev/null |
    sed 's|.*refs/tags/||; s|\^{}$||' | sort -u |
    awk '{ key = $0; sub(/^v/, "", key); print key "\t" $0 }' |
    sort -V | tail -1 | cut -f2) || return 0
  [[ -n $tag ]] || return 0

  # --depth 1 so this never undoes the history-shrinking migration. --force
  # because .git is copied from the source clone, which may carry a stale tag of
  # the same name, and git leaves such a tag alone while still exiting 0.
  git -C "$HYPRSIMPLE_PATH" fetch --quiet --force --depth 1 origin tag "$tag" 2>/dev/null || return 0
  git -C "$HYPRSIMPLE_PATH" checkout --quiet --detach "$tag" 2>/dev/null || return 0

  echo -e "${GREEN}Following releases, now on $tag.${NC}"
  echo "Run 'hyprsimple-update main' if you would rather track main."
}

echo ""
echo -e "${YELLOW}Installing hyprsimple to $HYPRSIMPLE_PATH...${NC}"
install_to_canonical_path
follow_latest_release

# A fresh install already ships every fix, so mark all migrations as done and
# let new users skip the entire history.
# Remove the obsolete shipped helper before recording completed migrations.
rm -f -- "$HOME/.local/bin/hyprsimple-muslimtify.sh"
MIGRATION_STATE_DIR="$HOME/.local/state/hyprsimple/migrations"
mkdir -p "$MIGRATION_STATE_DIR/skipped"
for migration in "$HYPRSIMPLE_PATH/migrations"/*.sh; do
  [[ -f $migration ]] && touch "$MIGRATION_STATE_DIR/$(basename "$migration")"
done

# Copy configuration files
echo ""
echo -e "${YELLOW}Copying configuration files...${NC}"

# Move an existing target (file, dir, or symlink) aside before writing over it.
#
# This began with `rm -rf "$1.backup"`, which destroyed the thing the backup
# existed for. The first install moves your own config to <target>.backup. A
# second install, run months later to repair something, deleted that and put
# hyprsimple's own previous copy there instead. Demonstrated on a fixture:
# after two installs the original was gone, with zero copies left anywhere, and
# .backup held hyprsimple v1.
#
# The first backup is the one worth keeping, because it is the only one holding
# what was there before hyprsimple ever ran. Anything after it gets a
# timestamped name, so nothing is ever destroyed.
#
# Preserve the original configuration across repeated installations.
backup_if_exists() {
  local target="$1" source="${2-}"
  [ -e "$target" ] || [ -L "$target" ] || return 0

  # Nothing worth preserving when what is there is already what is about to be
  # written. Without this, re-running the installer files a timestamped backup
  # of hyprsimple's own unchanged scripts every time.
  if [ -n "$source" ] && [ -f "$source" ] && [ -f "$target" ] && cmp -s "$source" "$target"; then
    return 0
  fi

  local backup="$target.backup"
  if [ -e "$backup" ] || [ -L "$backup" ]; then
    backup="$target.backup.$(date +%s)"
  fi

  echo -e "${YELLOW}Backing up existing $target to $backup${NC}"
  mv "$target" "$backup"
}

# Copy .config directories and files
for item in "$DOTFILES_DIR/.config"/*; do
  basename_item=$(basename "$item")

  target="$HOME/.config/$basename_item"
  backup_if_exists "$target" "$item"

  if [ -d "$item" ]; then
    cp -r "$item" "$target"
    echo -e "${GREEN}Copied:${NC} $basename_item"
  elif [ -f "$item" ]; then
    cp "$item" "$target"
    echo -e "${GREEN}Copied:${NC} $basename_item"
  fi
done

# Copy scripts
echo ""
echo -e "${YELLOW}Installing scripts to ~/.local/bin...${NC}"
mkdir -p "$HOME/.local/bin"

for script in "$DOTFILES_DIR/.local/bin"/*.sh "$DOTFILES_DIR/.local/bin"/*.fish "$DOTFILES_DIR/.local/bin/hyprsimple-plugin"; do
  if [ -f "$script" ]; then
    target="$HOME/.local/bin/$(basename "$script")"
    backup_if_exists "$target" "$script"
    cp "$script" "$target"
    chmod +x "$target"
    echo -e "${GREEN}Copied:${NC} $(basename "$script")"
  fi
done

# Copy .local/share assets
if [ -d "$DOTFILES_DIR/.local/share" ]; then
  echo ""
  echo -e "${YELLOW}Copying .local/share assets...${NC}"
  mkdir -p "$HOME/.local/share"
  for item in "$DOTFILES_DIR/.local/share"/*; do
    if [ -e "$item" ]; then
      basename_item=$(basename "$item")
      target="$HOME/.local/share/$basename_item"
      backup_if_exists "$target" "$item"
      cp -r "$item" "$target"
      echo -e "${GREEN}Copied:${NC} .local/share/$basename_item"
    fi
  done
fi

# ======================================
#  Hardware Auto-Detection
# ======================================
# After the config copy, because detect_and_install_nvidia writes a block into
# ~/.config/uwsm/env and a copy made after it would put the shipped file back.
echo ""
echo -e "${YELLOW}Running hardware detection...${NC}"

keep_small_panels_unscaled || true
detect_and_install_nvidia || true
detect_and_install_vulkan || true
detect_and_install_intel_video || true

echo -e "${GREEN}Hardware detection complete${NC}"
echo ""

# Enable and start services
echo ""
echo -e "${YELLOW}Enabling system services...${NC}"
systemctl --user enable --now pipewire pipewire-pulse wireplumber || true

# Enable battery monitor timer (if systemd files exist)
if [ -f "$HOME/.config/systemd/user/battery-monitor.timer" ]; then
  echo -e "${YELLOW}Enabling battery monitor timer...${NC}"
  systemctl --user daemon-reload
  # enable, not enable --now. The timer is wanted by graphical-session.target,
  # and the install runs from a TTY or another session where that target is not
  # up, so --now started a timer that would fire battery-monitor.sh with no
  # compositor: on a low battery that dims the panel and sends a notification
  # into a bus with no display, which is the case this ordering exists to
  # avoid. The session starts it.
  systemctl --user enable battery-monitor.timer
  echo -e "${GREEN}Battery monitor enabled${NC}"
fi

# Bluetooth audio auto-switching.
#
# enable, not enable --now, for the reason above: the unit is wanted by
# graphical-session.target, which is not up while the installer runs.
if [ -f "$HOME/.config/systemd/user/hyprsimple-audio-autoswitch.service" ]; then
  echo -e "${YELLOW}Enabling bluetooth audio auto-switching...${NC}"
  systemctl --user daemon-reload
  systemctl --user enable hyprsimple-audio-autoswitch.service
  echo -e "${GREEN}Bluetooth audio auto-switching enabled${NC}"
fi

# hyprsunset, through the unit its own package ships rather than a bare uwsm
# scope. autostart.lua used to run `uwsm app -- hyprsunset`, which has no
# restart policy at all, and hyprsunset does not survive a suspend: measured on
# one machine across two cycles, started at login with hypridle and
# the bar, and the only one of them gone afterwards, both times. Nothing
# brought it back, so every profile in hyprsunset.conf stopped applying for the
# rest of the session.
#
# The drop-in beside it raises Restart from on-failure to always, because
# on-failure does not cover the clean exit hyprsunset makes when its output
# goes. A symlink, so an update to it reaches every
# machine without a migration.
if [ -f /usr/lib/systemd/user/hyprsunset.service ]; then
  echo -e "${YELLOW}Enabling hyprsunset...${NC}"
  mkdir -p "$HOME/.config/systemd/user/hyprsunset.service.d"
  ln -sfn "$HYPRSIMPLE_PATH/default/systemd/hyprsunset-restart.conf" \
    "$HOME/.config/systemd/user/hyprsunset.service.d/10-hyprsimple.conf"
  systemctl --user daemon-reload
  # enable, not enable --now, for the reason above: the unit is wanted by
  # graphical-session.target and carries ConditionEnvironment=WAYLAND_DISPLAY,
  # so there is nothing for --now to start from the install. The session does.
  systemctl --user enable hyprsunset.service
  echo -e "${GREEN}hyprsunset enabled${NC}"
fi

# Initialize Theme Manager (Default: hyprsimple, the theme made from Hypri's colours)
DEFAULT_THEME="hyprsimple"
echo ""
echo -e "${YELLOW}Initializing Theme Manager (Default: ${DEFAULT_THEME})...${NC}"
CACHE_DIR="$HOME/.cache"
mkdir -p "$CACHE_DIR"
mkdir -p "$HOME/.config/btop/themes"

# hyprlock, hypridle and xdph source their defaults through this link, so no
# config file has to hardcode an install path that HYPRSIMPLE_PATH can change.
ln -sfn "$HYPRSIMPLE_PATH/default/hypr" "$HOME/.config/hypr/hyprsimple"

# Live wallpaper is off unless someone turns it on, in the wallpaper picker. It
# cycles through a theme's backgrounds, and nearly every theme ships one, so on
# by default it did nothing a person could see. A flag already there is left
# alone: on a machine being installed again it is that person's choice.

# Apply the default theme via theme-switcher.sh (skip runtime reloads — Hyprland isn't running yet)
THEME_SWITCHER_NO_RELOAD=1 bash "$HOME/.local/bin/theme-switcher.sh" "$DEFAULT_THEME"

# The cursor theme is persisted by theme-switcher.sh, which the line above just
# ran. It used to be done here instead, which meant it happened only at install
# time and only for whichever theme was the default, so switching themes later
# never updated it.
echo -e "${GREEN}Theme initialized${NC}"

mkdir -p ~/Videos
mkdir -p ~/Pictures

# Wire the shell-init script into the rc file for the user's actual login shell
echo -e "${YELLOW}Configuring shell integration...${NC}"
bash "$HOME/.local/bin/terminal.sh" || true

# Install the default external integration before starting the bar.
FAILED_PLUGINS=()
plugin_manager="$HOME/.local/bin/hyprsimple-plugin"
plugin_dir="${HYPRSIMPLE_PLUGIN_ROOT:-$HOME/.local/share/hyprsimple-plugins}/muslimtify"
if [[ -d $plugin_dir ]]; then
  plugin_action=(enable muslimtify)
else
  plugin_action=(install https://github.com/muslimtify-org/muslimtify-hyprsimple.git)
fi
if ! "$plugin_manager" "${plugin_action[@]}" || ! muslimtify daemon status; then
  if [[ -d ${HYPRSIMPLE_PLUGIN_ROOT:-$HOME/.local/share/hyprsimple-plugins}/muslimtify ]]; then
    retry="$HOME/.local/bin/hyprsimple-plugin enable muslimtify"
  else
    retry="$HOME/.local/bin/hyprsimple-plugin install https://github.com/muslimtify-org/muslimtify-hyprsimple.git"
  fi
  echo "Default Muslimtify plugin installation failed. Retry: $retry" >&2
  FAILED_PLUGINS+=("Muslimtify: retry $retry (daemon recovery: muslimtify daemon install)")
fi

hyprctl reload || true
bash "$HOME/.local/bin/hyprsimple-restart-bar.sh"
echo -e "${YELLOW}Starting the bar...${NC}"
sleep 3

# Set default volume to 65% for clean audio output combined with
# ~/.config/pipewire/pipewire.conf.d/99-input-denoising.conf
pactl set-source-volume @DEFAULT_SOURCE@ 65%

systemctl --user enable --now hyprpaper.service || true
systemctl --user enable --now hyprpolkitagent.service || true
# thermald is Intel-only and pointless on AMD or on a desktop, so gate it.
# Skipped where intel_lpmd already runs, which is the daemon CachyOS's chwd
# enables for the same job. Two thermal policies pulling at one CPU is worse
# than one. --needed, so a thermald the distribution installed is left alone.
if bash "$DOTFILES_DIR/.local/bin/hw-intel-laptop.sh"; then
  if systemctl is-active --quiet intel_lpmd; then
    echo -e "${GREEN}intel_lpmd already manages thermals on this machine, so thermald is not installed${NC}"
  else
    install_packages sudo pacman -S --needed --noconfirm -- thermald
    sudo systemctl enable --now thermald || true
    echo -e "${GREEN}thermald enabled (Intel laptop detected)${NC}"
  fi
else
  echo -e "${YELLOW}Skipping thermald (not an Intel laptop)${NC}"
fi

echo ""
if (( ${#FAILED_PACKAGES[@]} + ${#FAILED_PLUGINS[@]} > 0 )); then
  echo -e "${RED}======================================"
  echo "  Installed, but ${#FAILED_PACKAGES[@]} package(s) and ${#FAILED_PLUGINS[@]} plugin(s) failed"
  echo -e "======================================${NC}"
  echo ""
  (( ${#FAILED_PACKAGES[@]} == 0 )) || printf '  %s\n' "${FAILED_PACKAGES[@]}"
  (( ${#FAILED_PLUGINS[@]} == 0 )) || printf '  %s\n' "${FAILED_PLUGINS[@]}"
  echo ""
  echo "Features depending on these will not work. Try installing them by hand,"
  echo "then re-run ./install.sh. To report it:"
  echo ""
  echo "  $(debug_command)"
  echo ""
else
  echo -e "${GREEN}======================================"
  echo "  Installation Complete!"
  echo -e "======================================${NC}"
fi
echo ""
echo "Configuration files have been copied to your home directory."
echo "Edit files in ~/.config/ directly to customise; updates will not overwrite them."
echo ""
echo "Log saved to $INSTALL_LOG"
echo ""

# Which app opens links, folders, images and PDFs, where none is chosen yet.
echo -e "${YELLOW}Setting default apps...${NC}"
"$HOME/.local/bin/hyprsimple-default-apps.sh" || true
echo ""

# A warning rather than a failed install, as with the network below.
echo -e "${YELLOW}Setting the Wi-Fi country...${NC}"
"$HOME/.local/bin/hyprsimple-wifi-country.sh" || true
echo ""

# Last, after everything that needs the network. The bar's network panel talks
# to NetworkManager, and a machine that came with iwd by itself is moved over
# here: its saved networks are copied, and the move is undone if the network
# does not come back. A machine already on NetworkManager is left as it is.
# Its exit status is not this script's: a network left as it was is not a
# failed install.
echo -e "${YELLOW}Setting up the network...${NC}"
"$HOME/.local/bin/hyprsimple-network-setup.sh" || true
echo ""

# Opt-in, and a warning rather than a failed install when it does not land:
# the desktop is installed either way, and the script can be run again later.
if [[ $SESSION_ENTRY == 1 ]]; then
  echo -e "${YELLOW}Adding the Hyprsimple login entry...${NC}"
  "$HOME/.local/bin/hyprsimple-session.sh" ||
    echo -e "${YELLOW}The login entry was not added. Run hyprsimple-session.sh later to add it.${NC}"
  echo ""
fi

echo "Next steps:"
echo "1. Log out and log back in to Hyprland"
echo "2. Customize ~/.config/hypr/monitors.lua for your setup"
echo "3. Update later with: hyprsimple-update"
echo ""

# Only ask when someone is there to answer, the same guard the prompt earlier
# in this file carries. Under curl-pipe stdin is the script itself, and the line
# this read would take as its answer is the `if` on the next line: the one that
# tests the answer. Bash then carries on parsing from inside a block whose
# opening it never saw.
logout=""
if [[ -t 0 ]]; then
  read -rp "Logout to take effect? (y/n) " logout
fi

if [ "$logout" == "y" ]; then
  echo "Logging out..."
  # hyprsimple's own logout, the same one SUPER + X and the power menu run. It
  # closes windows and waits for them before stopping the session.
  #
  # This was `hyprctl dispatch exit`, which tears the compositor down at once.
  # A browser still flushing its profile is killed, which is the single thing
  # hypr-logout.sh was written to prevent, and the installer was the one place
  # still doing it. It is also the wrong call under uwsm, which wants its
  # session stopped rather than its compositor shot: `uwsm stop`, which
  # hypr-logout.sh ends with.
  #
  # An install run from a TTY has no session to leave. Saying so beats
  # hyprctl printing a socket error and the script exiting as though it worked.
  if pgrep -x Hyprland >/dev/null 2>&1; then
    "$HOME/.local/bin/hypr-logout.sh"
  else
    echo "No Hyprland session is running here, so there is nothing to log out of."
    echo "Log in to Hyprland to pick up the changes."
  fi
else
  echo "Exiting..."
  exit
fi
