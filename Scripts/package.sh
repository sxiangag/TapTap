#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
./test.sh
stage=$(mktemp -d .build/package.XXXXXX)
trap 'rm -rf "$stage"' EXIT
COPYFILE_DISABLE=1 ditto -c -k --norsrc --keepParent dist/TapTap.app "$stage/TapTap-macOS.zip"
zip -qr "$stage/TapTap-Source.zip" Sources Scripts Tests docs README.md .gitignore build.sh test.sh Resources \
  -x 'Resources/words.sqlite*' 'Resources/TapTap.icns' '*__pycache__*' '*.DS_Store'
for archive in "$stage"/*.zip; do
  unzip -tq "$archive"
  mv -f "$archive" dist/
done
