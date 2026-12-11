#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="$(<"$ROOT/VERSION")"
DIST="$ROOT/outputs"
APP="$DIST/MusicShuffle.app"
ARCHIVE="MusicShuffle-$VERSION-macOS.zip"

if [[ -z "${MUSICSHUFFLE_SIGNING_IDENTITY:-}" || "${MUSICSHUFFLE_SIGNING_IDENTITY}" == "-" ]]; then
  echo 'Set MUSICSHUFFLE_SIGNING_IDENTITY to an Apple code-signing identity.' >&2
  exit 1
fi

"$BASH" "$ROOT/Scripts/build_app.sh"
signature="$(codesign -dv --verbose=4 "$APP" 2>&1)"
if ! grep -Eq '^Authority=(Apple Development|Developer ID Application):' <<< "$signature"; then
  echo 'The app needs an Apple Development or Developer ID Application signature.' >&2
  exit 1
fi
cd "$DIST"
ditto -c -k --keepParent "$APP" "$ARCHIVE"
shasum -a 256 "$ARCHIVE" > "$ARCHIVE.sha256"
cat "$ARCHIVE.sha256"
