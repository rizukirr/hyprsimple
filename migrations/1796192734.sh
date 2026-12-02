echo "Remove hotspot.sh, replaced by NetworkManager's own hotspot"

OLD="$HOME/.local/bin/hotspot.sh"

[[ -e $OLD ]] || exit 0

rm -f "$OLD"

if [[ -e $OLD ]]; then
  echo "Could not remove $OLD" >&2
  exit 1
fi

echo "hotspot.sh is gone. NetworkManager makes a hotspot itself:"
echo "  nmcli device wifi hotspot ifname <wifi-interface> ssid <name> password <password>"
exit 0
