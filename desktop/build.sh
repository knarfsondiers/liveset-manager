#!/bin/sh
# Build the desktop app for the system it runs on (macOS: .app, Windows: .exe folder,
# Linux: folder). PyInstaller builds for its own system only: build each one on it
# (or with the GitHub workflow .github/workflows/desktop.yml).
set -e
cd "$(dirname "$0")"
[ -d .venv ] || "${PYTHON:-python3}" -m venv .venv
PY=.venv/bin/python; [ -x "$PY" ] || PY=.venv/Scripts/python
"$PY" -m pip install -q -r requirements.txt pyinstaller
# the version: VERSION (bumped for each binary), plus the commit and the date of this build
VERSION=$(cat ../norns/liveset_manager/VERSION)
COMMIT=$(git rev-parse --short HEAD)$(git diff --quiet HEAD -- .. || echo "+changes")
echo "$COMMIT, $(date '+%Y-%m-%d %H:%M')" > ../norns/liveset_manager/BUILD
SEP=":"; case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) SEP=";";; esac
"$PY" -m PyInstaller --noconfirm --clean --windowed --name "Liveset Manager" \
  --paths . \
  --add-data "norns_shim.lua${SEP}desktop" --add-data "live.lua${SEP}desktop" \
  --add-data "engine.py${SEP}desktop" \
  --add-data "../norns/liveset_manager${SEP}norns/liveset_manager" \
  --add-data "../LICENSE${SEP}." \
  --hidden-import lupa.lua53 --collect-submodules lupa \
  --hidden-import http.server --hidden-import urllib.parse --hidden-import rtmidi \
  liveset_app.py
rm -f ../norns/liveset_manager/BUILD
# macOS: the version in Finder's Get Info, then sign again (ad hoc) after the change
if [ -d "dist/Liveset Manager.app" ]; then
  PLIST="dist/Liveset Manager.app/Contents/Info.plist"
  plutil -replace CFBundleShortVersionString -string "$VERSION" "$PLIST"
  plutil -replace CFBundleVersion -string "$VERSION ($COMMIT)" "$PLIST"
  codesign --force --deep -s - "dist/Liveset Manager.app"
fi
# one app only: on macOS the .app holds everything, the bare folder beside it and the
# work folder are leftovers that look like a second app
if [ -d "dist/Liveset Manager.app" ]; then rm -rf "dist/Liveset Manager" build; fi
echo "built: dist/ — Liveset Manager $VERSION ($COMMIT)"
