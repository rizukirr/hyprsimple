echo "Set the Wi-Fi country from the timezone, where none is set"

# install.sh runs the same script on a new install. It leaves a machine alone
# where a country is already set, and fails when wireless-regdb did not get
# installed, so the next update tries again.
bash "$HYPRSIMPLE_PATH/.local/bin/hyprsimple-wifi-country.sh" || exit 1
