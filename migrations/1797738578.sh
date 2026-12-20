echo "Install a keyring, so apps can save passwords"

# Apps save passwords through the D-Bus name org.freedesktop.secrets, and plain
# Arch installs nothing that answers it. install.sh installs gnome-keyring now,
# and this does the same for a machine installed before it did.
#
# pacman -T asks whether an installed package provides the name, so a machine
# with kwallet or KeePassXC is left alone.

pacman -T org.freedesktop.secrets >/dev/null && exit 0

sudo pacman -S --needed --noconfirm gnome-keyring || exit 1

echo "  Installed gnome-keyring"
echo "  The first app that saves a password may ask you to choose one for the keyring."
