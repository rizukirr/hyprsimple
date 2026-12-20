#!/bin/bash
# hyprsimple-wifi-country.sh enables the line for the timezone's country in the
# file wireless-regdb ships. A country somebody already set, anywhere, stays.
#
# Everything runs against a fixture root. sudo is a stub that only records and
# runs the command, so nothing under the real /etc is read or written.

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$REPO/.local/bin/hyprsimple-wifi-country.sh"
MIGRATION="$(grep -lF 'hyprsimple-wifi-country.sh' "$REPO"/migrations/*.sh | head -1)"
TMP="$(mktemp -d)"
trap 'rm -rf "${TMP:?}"' EXIT

failures=0
pass() { printf 'ok - %s\n' "$1"; }
check() {
  if [[ $2 == "$3" ]]; then pass "$1"
  else printf 'not ok - %s (want %s, got %s)\n' "$1" "$3" "$2" >&2; failures=$((failures + 1)); fi
}

STUB="$TMP/bin"; mkdir -p "$STUB" "$TMP/home/.local/bin"
cp "$SCRIPT" "$TMP/home/.local/bin/" 2>/dev/null
export CALL_LOG="$TMP/calls"
cat >"$STUB/sudo" <<'STUBEOF'
#!/bin/bash
printf '%s\n' "$*" >>"$CALL_LOG"
[[ ${SUDO_FAILS:-} == "$1" ]] && exit 1
"$@"
STUBEOF
chmod +x "$STUB/sudo"

ROOT="$TMP/root"
CONF="$ROOT/etc/conf.d/wireless-regdom"
# A machine as wireless-regdb leaves it, in the given timezone.
machine() {
  rm -rf "$ROOT"
  mkdir -p "$ROOT"/etc/{conf.d,modprobe.d,udev/rules.d,systemd/system,iwd,wpa_supplicant} \
    "$ROOT"/usr/lib/{modprobe.d,udev/rules.d} "$ROOT/usr/share/zoneinfo" "$ROOT/proc"
  ln -s "/usr/share/zoneinfo/$1" "$ROOT/etc/localtime"
  printf '%s\n' '#' '# Wireless regulatory domain configuration' '#' '' \
    '#WIRELESS_REGDOM="00"' '#WIRELESS_REGDOM="CI"' '#WIRELESS_REGDOM="DE"' \
    '#WIRELESS_REGDOM="ID"' '#WIRELESS_REGDOM="IN"' >"$CONF"
  printf '%s\t%s\t%s\n' '#code' coordinates TZ CI +0519-00402 Africa/Abidjan \
    DE +5230+01322 Europe/Berlin ID -0610+10648 Asia/Jakarta \
    IN +2232+08822 Asia/Kolkata MM +1647+09610 Asia/Yangon >"$ROOT/usr/share/zoneinfo/zone.tab"
  printf '%s\n' 'L Asia/Kolkata Asia/Calcutta' 'L Africa/Abidjan Iceland' \
    'L Europe/Berlin Atlantic/Jan_Mayen' 'L Etc/UTC UTC' >"$ROOT/usr/share/zoneinfo/tzdata.zi"
  # The package's own rule mentions the setting and sets no country.
  echo 'ACTION=="add", RUN+="/usr/bin/set-wireless-regdom"' >"$ROOT/usr/lib/udev/rules.d/85-regulatory.rules"
  echo 'root=/dev/sda2 rw quiet' >"$ROOT/proc/cmdline"
  echo '# options cfg80211 ieee80211_regdom=US' >"$ROOT/etc/modprobe.d/notes.conf"
}

rc=0
run() {
  : >"$CALL_LOG"
  HYPRSIMPLE_ROOT="$ROOT" HYPRSIMPLE_PATH="$REPO" HOME="$TMP/home" \
    PATH="$STUB:/usr/bin:/bin" bash "${1:-$SCRIPT}" >"$TMP/out" 2>&1
  rc=$?
}
enabled() { grep -v '^#' "$CONF" | grep -v '^$' | tr '\n' ' '; }

machine Asia/Jakarta
run
check "the timezone's country is set, and only that one" "$(enabled)" 'WIRELESS_REGDOM="ID" '
check "and it succeeds" "$rc" "0"
run
check "a second run changes nothing" "$(enabled)" 'WIRELESS_REGDOM="ID" '
check "and does not ask for sudo" "$(wc -l <"$CALL_LOG")" "0"
check "and succeeds" "$rc" "0"

machine Asia/Calcutta
run
check "an old timezone name is resolved" "$(enabled)" 'WIRELESS_REGDOM="IN" '

untouched() {
  local before; before="$(cat "$CONF")"
  run
  check "$1: the file is unchanged" "$([[ $(cat "$CONF") == "$before" ]] && echo yes || echo no)" "yes"
  check "$1: it succeeds" "$rc" "0"
}
for zone in UTC Iceland Atlantic/Jan_Mayen Asia/Yangon Nowhere/Real; do
  machine "$zone"
  untouched "timezone $zone"
  check "timezone $zone: sudo is not called" "$(wc -l <"$CALL_LOG")" "0"
done
machine Asia/Jakarta; rm "$ROOT/etc/localtime"
untouched "no timezone"

# A country already set, one place at a time.
already() {
  machine Asia/Jakarta
  mkdir -p "$(dirname "$ROOT/$1")"
  printf '%s\n' "$2" >>"$ROOT/$1"
  untouched "set in $1"
  check "set in $1: sudo is not called" "$(wc -l <"$CALL_LOG")" "0"
}
already etc/conf.d/wireless-regdom 'WIRELESS_REGDOM="DE"'
already etc/modprobe.d/wifi.conf 'options cfg80211 ieee80211_regdom=DE'
already usr/lib/modprobe.d/wifi.conf 'options cfg80211 ieee80211_regdom=DE'
already proc/cmdline 'quiet cfg80211.ieee80211_regdom=DE'
already etc/udev/rules.d/90-wifi.rules 'ACTION=="add", RUN+="/usr/bin/iw reg set DE"'
already usr/lib/udev/rules.d/85-iw-regulatory.rules 'ENV{SYSTEMD_WANTS}+="cachyos-iw-set-regdomain.service"'
already etc/systemd/system/wifi-country.service 'ExecStart=/usr/bin/iw reg set DE'
already etc/iwd/main.conf 'Country=DE'
already etc/wpa_supplicant/wpa_supplicant.conf 'country=DE'

# wpa_supplicant files hold passwords, so only root can read them. The stub
# makes the file readable for the length of the call, as root would see it.
if (( EUID != 0 )); then
  machine Asia/Jakarta
  secret="$ROOT/etc/wpa_supplicant/wpa_supplicant.conf"
  echo 'country=DE' >"$secret"; chmod 000 "$secret"
  cp "$STUB/sudo" "$TMP/sudo.plain"
  sed -i "s|^\"\\\$@\"\$|chmod 600 '$secret'; \"\$@\"; rc=\$?; chmod 000 '$secret'; exit \$rc|" "$STUB/sudo"
  check "the root-only stub is in place" "$(grep -c 'chmod 600' "$STUB/sudo")" "1"
  untouched "set in a file only root can read"
  cp "$TMP/sudo.plain" "$STUB/sudo"
fi

machine Asia/Jakarta; rm "$CONF"
run
check "with wireless-regdb missing it fails, so it is tried again" "$rc" "1"
for step in true sed; do
  machine Asia/Jakarta
  SUDO_FAILS="$step" run
  check "a failed sudo $step fails" "$rc" "1"
  check "and sets nothing" "$(enabled)" ""
done

check "a migration calls the script" "$([[ -n $MIGRATION ]] && echo yes || echo no)" "yes"
if [[ -n $MIGRATION ]]; then
  machine Asia/Jakarta
  run "$MIGRATION"
  check "the migration sets the country" "$(enabled)" 'WIRELESS_REGDOM="ID" '
  check "and succeeds" "$rc" "0"
  machine Asia/Jakarta; rm "$CONF"
  run "$MIGRATION"
  check "the migration fails with the script, so the next update tries again" "$rc" "1"
fi

check "packages.txt lists wireless-regdb" "$(grep -cx wireless-regdb "$REPO/packages.txt")" "1"
copy_line="$(grep -nF 'Installing scripts to ~/.local/bin' "$REPO/install.sh" | cut -d: -f1)"
call_line="$(grep -n '^"$HOME/.local/bin/hyprsimple-wifi-country.sh" || true' "$REPO/install.sh" | cut -d: -f1)"
check "install.sh calls it once the scripts are copied, and survives its failure" \
  "$(( ${copy_line:-0} > 0 && ${call_line:-0} > ${copy_line:-0} ))" "1"

if (( failures > 0 )); then
  printf '\n%s check(s) failed\n' "$failures" >&2
  exit 1
fi
printf '\nall checks passed\n'
