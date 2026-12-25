#!/bin/sh
# Deploy norns/liveset_manager to norns (dust/code/liveset_manager): backup of the code
# in place first, then the files, with BUILD (commit and date) so the editor shows which
# version runs. Usage: ./deploy_norns.sh [label]   (label names the backup)
set -e
cd "$(dirname "$0")"
HOST=${NORNS:-we@norns.local}
LABEL=${1:-$(date '+%Y%m%d-%H%M')}
VERSION=$(cat norns/liveset_manager/VERSION)
COMMIT=$(git rev-parse --short HEAD)$(git diff --quiet HEAD -- norns || echo "+changes")
ssh "$HOST" "mkdir -p ~/dust/data/liveset/.backups && cd ~/dust/code && tar czf ~/dust/data/liveset/.backups/code-liveset_manager-before-$LABEL.tgz liveset_manager"
echo "$COMMIT, $(date '+%Y-%m-%d %H:%M')" > norns/liveset_manager/BUILD
rsync -ac --delete --exclude '__pycache__' --exclude '.DS_Store' norns/liveset_manager/ "$HOST:dust/code/liveset_manager/"
rm -f norns/liveset_manager/BUILD
echo "deployed: Liveset Manager $VERSION ($COMMIT) — backup code-liveset_manager-before-$LABEL.tgz"
echo "reload the script on norns (SELECT) when lib/ or web/server.py changed"
