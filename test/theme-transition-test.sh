#!/bin/bash
# Checks how theme-switcher.sh drives the bar's theme switch animation: when it
# begins, how long it waits, when it ends, and that a missing or silent bar
# never changes the switch itself. Throwaway home only. The animation is
# checked live on a desktop, since CI has no compositor to capture.

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BIN="$REPO/.local/bin"
BAR="$REPO/default/quickshell"
TMP="$(mktemp -d)"
trap 'rm -rf "${TMP:?}"' EXIT

must_be_fixture() {
  if [[ -z ${1:-} || $1 != "$TMP"/* ]]; then
    printf 'not ok - refusing to operate outside the fixture: %s\n' "${1:-<empty>}" >&2
    exit 1
  fi
}

failures=0
pass() { printf 'ok - %s\n' "$1"; }
fail() { printf 'not ok - %s\n' "$1" >&2; failures=$((failures + 1)); }
check() {
  if [[ $2 == "$3" ]]; then pass "$1"
  else printf 'not ok - %s (want %s, got %s)\n' "$1" "$3" "$2" >&2; failures=$((failures + 1)); fi
}
for helper in pass fail check; do
  declare -F "$helper" >/dev/null || { printf 'not ok - helper %s missing\n' "$helper" >&2; exit 1; }
done

STUB="$TMP/bin"
mkdir -p "$STUB"
LOG="$TMP/calls"
# qs and hyprctl write to one log, so the order between them can be read. qs
# logs what follows "ipc call bar", the sixth argument on.
# QS_READY and QS_FAIL and HYPRCTL_NO_CURSOR choose how they answer.
cat >"$STUB/qs" <<EOS
#!/bin/bash
echo "qs \${*:6}" >>"$LOG"
[[ -n \${QS_FAIL:-} ]] && exit 1
[[ \$* == *themeTransitionReady* ]] && echo "\${QS_READY:-true}"
exit 0
EOS
cat >"$STUB/hyprctl" <<EOS
#!/bin/bash
echo "hyprctl \$*" >>"$LOG"
if [[ \$1 == cursorpos ]]; then
  [[ -n \${HYPRCTL_NO_CURSOR:-} ]] && exit 1
  echo "517, 702"
fi
exit 0
EOS
for tool in gsettings systemctl pkill notify-send; do
  printf '#!/bin/bash\nexit 0\n' >"$STUB/$tool"
done
chmod +x "$STUB"/*

HOME_DIR="$TMP/home"
must_be_fixture "$HOME_DIR"
setup_home() {
  rm -rf "${TMP:?}/home"
  mkdir -p "$HOME_DIR/.local/bin" "$HOME_DIR/.config/uwsm" "$HOME_DIR/.cache" \
    "$HOME_DIR/.config/hypr/themes/plain"
  cp "$BIN/theme-switcher.sh" "$BIN/hypr-helpers.sh" "$BIN/theme-apply-templates.sh" \
    "$BIN/hyprsimple-require.sh" "$BIN/hyprsimple-theme-deliver.sh" \
    "$HOME_DIR/.local/bin/"
  : >"$HOME_DIR/.config/uwsm/env"
  : >"$LOG"
}
switch_to() {
  HOME="$HOME_DIR" PATH="$STUB:/usr/bin:/bin" "$@" \
    bash "$HOME_DIR/.local/bin/theme-switcher.sh" "$THEME_ARG" >/dev/null 2>&1
}
line_of() { grep -n -m1 -- "$1" "$LOG" | cut -d: -f1; }
count_of() { grep -c -- "$1" "$LOG"; }

# A bar that freezes at once.
setup_home
THEME_ARG=plain switch_to env
check "the switch begins at the pointer" "$(count_of 'qs beginThemeTransition 517 702')" "1"
check "and asks once whether the screens are frozen" "$(count_of 'qs themeTransitionReady')" "1"
check "and ends once" "$(count_of 'qs endThemeTransition')" "1"
begin=$(line_of 'qs beginThemeTransition 517 702'); reload=$(line_of 'hyprctl reload'); end=$(line_of 'qs endThemeTransition')
check "the freeze comes before the reload" "$([[ -n $begin && -n $reload && $begin -lt $reload ]] && echo yes || echo no)" "yes"
check "and the end after it" "$([[ -n $reload && -n $end && $reload -lt $end ]] && echo yes || echo no)" "yes"

# A bar that never says it is ready.
setup_home
THEME_ARG=plain switch_to env QS_READY=false
check "a bar that never freezes is asked 12 times" "$(count_of 'qs themeTransitionReady')" "12"
check "and the theme is applied anyway" "$(count_of 'hyprctl reload')" "1"
check "and the transition still ended" "$(count_of 'qs endThemeTransition')" "1"

# No bar at all.
setup_home
THEME_ARG=plain switch_to env QS_FAIL=1
check "with no bar the theme is applied" "$(count_of 'hyprctl reload')" "1"
check "and the bar is asked nothing more" "$(count_of 'qs themeTransitionReady')$(count_of 'qs endThemeTransition')" "00"

# No pointer position.
setup_home
THEME_ARG=plain switch_to env HYPRCTL_NO_CURSOR=1
check "with no pointer the circle starts from the centre" "$(count_of 'beginThemeTransitionCentred')" "1"

# Install, and a theme that does not exist.
setup_home
THEME_ARG=plain switch_to env THEME_SWITCHER_NO_RELOAD=1
check "an install run makes no transition calls" "$(count_of 'qs ')" "0"
setup_home
THEME_ARG=missing switch_to env
check "a missing theme makes no transition calls" "$(count_of 'qs ')" "0"

# The bar side, read rather than run.
TRANSITION_QML="$BAR/system/ThemeTransition.qml"
for fn in beginThemeTransition beginThemeTransitionCentred themeTransitionReady endThemeTransition themeTransitionPhase; do
  check "the bar answers $fn" "$(grep -c "function $fn(" "$BAR/shell.qml")" "1"
done
check "the overlay is loaded only during a switch" \
  "$(grep -c 'active: root.phase !== "idle"' "$TRANSITION_QML")" "1"
check "and passes every click through" "$(grep -c 'mask: Region {}' "$TRANSITION_QML")" "1"
check "and takes no keyboard focus" "$(grep -c 'keyboardFocus: WlrKeyboardFocus.None' "$TRANSITION_QML")" "1"
# The mask reads the circle through a ShaderEffectSource. A hidden item with a
# layer, the usual idiom, gave an empty mask on a real desktop: the old screen
# stayed whole for the whole reveal and then vanished in one frame.
check "the mask is the circle drawn through a ShaderEffectSource" \
  "$(grep -c 'maskSource: holeTexture' "$TRANSITION_QML")$(grep -c 'hideSource: true' "$TRANSITION_QML")" "11"
# The picker freezes nothing itself, but a theme it applies does, and a picker
# still closing was frozen half drawn over the whole switch. So it applies once
# its close animation has finished, and Hyprland adds no fade of its own to the
# overlay.
PICKER_QML="$BAR/panels/ImagePickerPanel.qml"
check "the popup says when it has finished closing" \
  "$(grep -c 'onFinished: panel.closed()' "$BAR/panels/PopupPanel.qml")" "1"
check "and the picker applies a theme only then" \
  "$(sed -n '/onClosed: {/,/^    }/p' "$PICKER_QML" | grep -c 'execDetached(\[...applyCommand, pendingKey\])')" "1"
check "a pick taken back by reopening is dropped" \
  "$(sed -n '/onOpenChanged: {/,/^    }/p' "$PICKER_QML" | grep -c 'pendingKey = ""')" "1"
check "Hyprland does not fade the overlay" \
  "$(grep -c 'namespace = "hyprsimple-theme-transition" }, no_anim = true' "$REPO/default/hypr/windows.lua")" "1"
check "the reveal takes 840 ms" "$(grep -c 'duration: 840' "$TRANSITION_QML")" "1"
check "and slows down at the end" "$(grep -c 'easing.type: Easing.OutCubic' "$TRANSITION_QML")" "1"

if ((failures > 0)); then
  printf '\n%s check(s) failed\n' "$failures" >&2
  exit 1
fi
printf '\nall checks passed\n'
