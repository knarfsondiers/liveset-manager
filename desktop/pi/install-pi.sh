#!/bin/bash
# First boot of the Pi: installs Liveset Manager (desktop app, no screen) as a service.
# Usage, as root: install-pi.sh [user]   (the account that runs it; by default the one that
# called sudo, else the first account of the Pi)
set -euxo pipefail
APP=/opt/liveset-manager
RUN_AS=${1:-${SUDO_USER:-$(id -nu 1000)}}
id "$RUN_AS" > /dev/null
apt-get update
apt-get install -y python3-venv python3-dev build-essential pkg-config libasound2-dev libjack-jackd2-dev
python3 -m venv $APP/venv
$APP/venv/bin/pip install -r $APP/desktop/requirements.txt
chown -R "$RUN_AS:" $APP
# No Wi-Fi power saving: the iPad drives the set through it
printf '[connection]\nwifi.powersave = 2\n' > /etc/NetworkManager/conf.d/90-liveset-powersave.conf
cat > /etc/systemd/system/liveset-manager.service <<UNIT
[Unit]
Description=Liveset Manager (no screen: http://liveset.local:8080/#/live)
After=network-online.target sound.target
Wants=network-online.target

[Service]
User=$RUN_AS
Environment=LIVESET_HOST=0.0.0.0 LIVESET_NO_BROWSER=1 PYTHONUNBUFFERED=1
ExecStart=/opt/liveset-manager/venv/bin/python /opt/liveset-manager/desktop/liveset_app.py
Nice=-10
Restart=always
RestartSec=2

[Install]
WantedBy=multi-user.target
UNIT
systemctl daemon-reload
systemctl enable --now liveset-manager.service
touch $APP/.installed
