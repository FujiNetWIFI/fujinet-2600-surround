#!/bin/sh
# install.sh -- puts the Surround relay on this host. Run as root:
#
#     ssh -t tschak@fujinet.online sudo sh fujinet-2600-surround/server/install.sh
#
# It installs sr-relay (built beforehand: make -C server/c strict) and its unit,
# opens TCP 9608 in ufw when ufw is on, and enables and starts the service,
# which lists the game in the Lobby. It never restarts one already running.
set -e
here=$(cd "$(dirname "$0")" && pwd)
port=9608
if [ "$(id -u)" != 0 ]; then
    echo "run it with sudo: sudo sh $0" >&2
    exit 1
fi
echo "sr-relay sha256 $(sha256sum "$here/c/sr-relay" | cut -c1-16)..."
install -m 755 -o tschak -g tschak "$here/c/sr-relay" /srv/atari2600/sr-relay
install -m 644 "$here/sr-relay.service" /etc/systemd/system/sr-relay.service
if ufw status | grep -q "^Status: active"; then
    ufw allow "$port"/tcp comment "Atari 2600 Surround"
fi
systemctl daemon-reload
systemctl enable --now sr-relay
sleep 2
systemctl --no-pager --lines 6 status sr-relay || true
if ss -ltn | grep -q ":$port "; then
    echo "the Surround relay is up on :$port"
else
    echo "sr-relay is NOT listening on :$port" >&2
    exit 1
fi
