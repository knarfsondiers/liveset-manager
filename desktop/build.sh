#!/bin/sh
# Build the desktop app for the system it runs on (macOS: .app, Windows: .exe folder,
# Linux: folder). PyInstaller builds for its own system only: build each one on it
# (or with the GitHub workflow .github/workflows/desktop.yml).
set -e
cd "$(dirname "$0")"
[ -d .venv ] || "${PYTHON:-python3}" -m venv .venv
PY=.venv/bin/python; [ -x "$PY" ] || PY=.venv/Scripts/python
"$PY" -m pip install -q -r requirements.txt pyinstaller
# macOS: the app must open on macOS 11 and later. Without a ready-made package for this
# Python, pip compiles python-rtmidi for the macOS of this very machine: compile it again
MACOS_MIN=11
too_recent() {  # the compiled files under $1 that ask for a later macOS
  find "$1" -type f \( -name '*.so' -o -name '*.dylib' -o -perm -u+x \) | while IFS= read -r f; do
    vtool -show-build "$f" 2>/dev/null | awk -v m="$MACOS_MIN" -v f="$f" \
      '($1 == "minos" || (old && $1 == "version")) { split($2, v, "."); if (v[1]+0 > m || (v[1]+0 == m && v[2]+0 > 0)) print f " (macOS " $2 ")" }
       $1 == "cmd" { old = ($2 == "LC_VERSION_MIN_MACOSX") }'
  done
}
if [ "$(uname -s)" = Darwin ]; then
  RTMIDI=$("$PY" -c 'import os, rtmidi; print(os.path.dirname(rtmidi.__file__))')
  if [ -n "$(too_recent "$RTMIDI")" ]; then
    MACOSX_DEPLOYMENT_TARGET=$MACOS_MIN.0 "$PY" -m pip install -q --force-reinstall --no-deps --no-cache-dir \
      --no-binary python-rtmidi "$("$PY" -m pip freeze | grep -i '^python.rtmidi==')"
  fi
fi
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
if [ -d "dist/Liveset Manager.app" ]; then
  LATER=$(too_recent "dist/Liveset Manager.app")
  if [ -n "$LATER" ]; then echo "these files need a macOS later than $MACOS_MIN:" >&2; echo "$LATER" >&2; exit 1; fi
fi
# one app only: on macOS the .app holds everything, the bare folder beside it and the
# work folder are leftovers that look like a second app
if [ -d "dist/Liveset Manager.app" ]; then rm -rf "dist/Liveset Manager" build; fi
echo "built: dist/ — Liveset Manager $VERSION ($COMMIT)"
