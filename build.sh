#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build/modules dist
if [[ ! -f Resources/words.sqlite || ${1:-} == --reindex ]]; then
  repo="${ECDICT_DIR:-$PWD/ECDICT}"
  if [[ ! -f "$repo/ecdict.csv" ]]; then repo="$HOME/Projects/TapTap/ECDICT"; fi
  if [[ ! -f "$repo/ecdict.csv" ]]; then echo 'Set ECDICT_DIR to the ECDICT checkout.' >&2; exit 1; fi
  args=("$repo/ecdict.csv")
  if [[ -f "$repo/stardict.7z" ]]; then
    tar -xOf "$repo/stardict.7z" stardict.csv > .build/stardict.csv
    args+=(.build/stardict.csv)
  fi
  python3 Scripts/import_dictionary.py "${args[@]}" Resources/words.sqlite
  cp "$repo/LICENSE" Resources/ECDICT-LICENSE.txt
fi
if [[ ! -f Resources/TapTap.icns || Scripts/Icon.swift -nt Resources/TapTap.icns ||
      Sources/QuoteMark.swift -nt Resources/TapTap.icns || Scripts/pack_icon.py -nt Resources/TapTap.icns ]]; then
  swiftc -module-cache-path .build/modules Scripts/Icon.swift Sources/QuoteMark.swift -o .build/render-icon
  .build/render-icon
  python3 Scripts/pack_icon.py
fi
target="$(uname -m)-apple-macos13.0"
app=dist/TapTap.app
mkdir -p "$app/Contents/"{Resources,MacOS}
swiftc -O -target "$target" -module-cache-path .build/modules Sources/*.swift -o .build/TapTap
cp .build/TapTap "$app/Contents/MacOS/TapTap.new"
mv -f "$app/Contents/MacOS/TapTap.new" "$app/Contents/MacOS/TapTap"
cp Resources/Info.plist "$app/Contents/"
# A running version may still have the old dictionary open.
for resource in Resources/{academic.tsv,words.sqlite,ECDICT-LICENSE.txt,TapTap.icns}; do
  dest="$app/Contents/Resources/${resource##*/}"
  if ! cmp -s "$resource" "$dest"; then
    cp "$resource" "$dest.new"
    mv -f "$dest.new" "$dest"
  fi
done
codesign --force --sign - --identifier com.siqi.TapTap "$app"
codesign --verify --strict "$app"
echo "$PWD/$app"
