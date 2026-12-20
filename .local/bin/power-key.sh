#!/bin/bash

# Make the power key open the power menu instead of shutting down at once.
#
#   power-key.sh hold   keep systemd-logind from acting on the key
#   power-key.sh held   succeed only while hyprsimple is the one holding it
#
# logind shuts the machine down the moment the key is pressed, whatever the
# compositor binds it to. It lets go of the key while a program holds an
# inhibitor lock on it, which the logged-in user may take without a password.
# Nothing under /etc changes, so the key still shuts down at the login screen,
# on a console after logging out, and if the lock is ever lost.
#
# A machine whose logind.conf or drop-ins say what the key does is left alone:
# the lock is not taken there, so held fails and the key binding does nothing.
# held fails too while another program holds the key, so that program keeps it.

WHO=hyprsimple
LOCK="${XDG_RUNTIME_DIR:?}/hyprsimple-power-key.lock"

case "${1:-}" in
  hold)
    # Runs at login and on every config reload, so usually it is held already.
    flock -n "$LOCK" true || exit 0

    # With no answer there is no telling whether the key is configured.
    config=$(systemd-analyze cat-config systemd/logind.conf 2>/dev/null) || exit 1
    # The lock would stop the long press as well, so either setting counts.
    grep -qE '^[[:space:]]*HandlePowerKey(LongPress)?[[:space:]]*=' <<<"$config" && exit 0

    # uwsm ends it with the session. flock keeps a second copy from starting.
    exec uwsm app -- flock -n "$LOCK" \
      systemd-inhibit --no-ask-password --what=handle-power-key --mode=block \
      --who="$WHO" --why="The power key opens the power menu" \
      sleep infinity
    ;;
  held)
    systemd-inhibit --list --json=short 2>/dev/null |
      jq -e --arg who "$WHO" '
        [.[] | select(.what | split(":") | index("handle-power-key")) | .who]
        | unique == [$who]' >/dev/null 2>&1
    ;;
  *)
    echo "usage: power-key.sh hold|held" >&2
    exit 2
    ;;
esac
