#!/bin/bash
# Premier démarrage du Pi : installe Liveset Manager (app bureau, sans écran) en service.
set -euxo pipefail
APP=/opt/liveset-manager
apt-get update
apt-get install -y python3-venv python3-dev build-essential pkg-config libasound2-dev libjack-jackd2-dev
python3 -m venv $APP/venv
$APP/venv/bin/pip install -r $APP/desktop/requirements.txt
chown -R knarf:knarf $APP
# Wi-Fi sans économie d'énergie : l'iPad pilote le set par là
printf '[connection]\nwifi.powersave = 2\n' > /etc/NetworkManager/conf.d/90-liveset-powersave.conf
cat > /etc/systemd/system/liveset-manager.service <<'UNIT'
[Unit]
Description=Liveset Manager (sans écran : http://liveset.local:8080/#/live)
After=network-online.target sound.target
Wants=network-online.target

[Service]
User=knarf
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
