#!/bin/sh
# Deploy the desktop app to a Raspberry Pi without a screen (/opt/liveset-manager, service
# liveset-manager, see docs/desktop.md): backup of the code in place first, then the files,
# with BUILD (commit and date), the Python packages if requirements.txt changed, and a
# restart of the service. Usage: ./deploy_pi.sh [label]   (label names the backup: s463…)
set -e
cd "$(dirname "$0")"
HOST=${LIVESET_PI:-knarf@liveset.local}
LABEL=${1:-$(date '+%Y%m%d-%H%M')}
VERSION=$(cat norns/liveset_manager/VERSION)
COMMIT=$(git rev-parse --short HEAD)$(git diff --quiet HEAD -- norns desktop || echo "+changes")
ssh "$HOST" "mkdir -p ~/backups && tar czf ~/backups/code-avant-$LABEL.tgz -C /opt/liveset-manager norns desktop"
echo "$COMMIT, $(date '+%Y-%m-%d %H:%M'), pi" > norns/liveset_manager/BUILD
rsync -ac --delete --exclude '__pycache__' --exclude '.DS_Store' norns/ "$HOST:/opt/liveset-manager/norns/"
rsync -ac --delete --exclude '__pycache__' --exclude '.DS_Store' --exclude '.venv' --exclude 'dist' --exclude 'build' desktop/ "$HOST:/opt/liveset-manager/desktop/"
rm -f norns/liveset_manager/BUILD
ssh "$HOST" "/opt/liveset-manager/venv/bin/pip install -q -r /opt/liveset-manager/desktop/requirements.txt && sudo systemctl restart liveset-manager"
echo "deployed: Liveset Manager $VERSION ($COMMIT) — backup ~/backups/code-avant-$LABEL.tgz on the Pi"
