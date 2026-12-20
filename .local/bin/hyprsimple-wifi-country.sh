#!/bin/bash

# Set the Wi-Fi country from the timezone, where no country is set yet.
#
# Without one, Linux keeps to the channels and power allowed everywhere.
# wireless-regdb ships /etc/conf.d/wireless-regdom with every country commented
# out, and a udev rule that applies the enabled one when the Wi-Fi stack loads.
# This enables the line for the timezone's country, so it counts from the next
# boot and never disturbs the connection it is run over.
#
# To change it later, edit that file.
#
# Exits 0 when the country is set or there is nothing to do. Exits 1 when
# wireless-regdb is missing or the file could not be written, so a caller can
# try again later.

set -u

# Overridable so the suite can arrange a machine without touching this one.
ROOT="${HYPRSIMPLE_ROOT:-}"
CONF="$ROOT/etc/conf.d/wireless-regdom"
ZONEINFO="$ROOT/usr/share/zoneinfo"

if [[ ! -f $CONF ]]; then
  echo "  wireless-regdb is not installed, so the Wi-Fi country is not set." >&2
  exit 1
fi

# Any uncommented line that sets a country, or runs something that does.
# cachyos-settings has a udev rule of its own, which this finds too. The rule
# wireless-regdb ships only applies $CONF, so it does not count.
country_already_set() {
  "$@" grep -rqsiE --exclude=85-regulatory.rules \
    '^[^#]*(regdom|iw reg set|country[[:space:]]*=)' \
    "$CONF" "$ROOT/proc/cmdline" \
    "$ROOT/etc/modprobe.d" "$ROOT/usr/lib/modprobe.d" \
    "$ROOT/etc/udev/rules.d" "$ROOT/usr/lib/udev/rules.d" \
    "$ROOT/etc/systemd/system" "$ROOT/etc/NetworkManager/dispatcher.d" \
    "$ROOT/etc/iwd" "$ROOT/etc/wpa_supplicant"
}
leave_alone() {
  echo "  The Wi-Fi country is already taken care of on this machine, so it is left as it is."
  exit 0
}
country_already_set && leave_alone

country_of() {
  awk -F'\t' -v zone="$1" '$3 == zone { print $1; exit }' "$ZONEINFO/zone.tab" 2>/dev/null
}

zone="$(readlink "$ROOT/etc/localtime")"
zone="${zone##*zoneinfo/}"
country="$(country_of "$zone")"

# An old name, such as Asia/Calcutta, is a link to the current one. The names
# listed here link to a zone in another country, or name no country at all, and
# a wrong country is worse than none.
if [[ -z $country ]]; then
  case "$zone" in
    CET | EET | EST | HST | MET | MST | WET | Iceland | Africa/Asmera | Africa/Timbuktu | \
      America/Coral_Harbour | America/Virgin | Antarctica/* | Atlantic/Jan_Mayen | \
      Pacific/Johnston | Pacific/Ponape | Pacific/Truk | Pacific/Yap) ;;
    *)
      country="$(country_of "$(awk -v zone="$zone" \
        '$1 == "L" && $3 == zone { print $2; exit }' "$ZONEINFO/tzdata.zi" 2>/dev/null)")"
      ;;
  esac
fi

if [[ -z $country ]]; then
  echo "  The timezone (${zone:-none}) does not name a country, so the Wi-Fi country is not set."
  echo "  To set it, uncomment your country in /etc/conf.d/wireless-regdom."
  exit 0
fi
if ! grep -qx "#WIRELESS_REGDOM=\"$country\"" "$CONF"; then
  echo "  wireless-regdb has no rules for $country, so the Wi-Fi country is not set."
  exit 0
fi

# Asked again as root, because files that hold Wi-Fi passwords are readable by
# nobody else.
sudo true || exit 1
country_already_set sudo && leave_alone

sudo sed -i "s/^#\(WIRELESS_REGDOM=\"$country\"\)\$/\1/" "$CONF"
if ! grep -qx "WIRELESS_REGDOM=\"$country\"" "$CONF"; then
  echo "  Could not set the Wi-Fi country in $CONF." >&2
  exit 1
fi
echo "  Wi-Fi country set to $country, from the timezone $zone. It applies from the next boot."
