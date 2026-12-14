#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
./build.sh
target="$(uname -m)-apple-macos13.0"
src=()
for f in Sources/*.swift; do
    [[ $f == Sources/main.swift ]] || src+=("$f")
done
swiftc -target "$target" -module-cache-path .build/modules "${src[@]}" Tests/Checks.swift -o .build/checks
.build/checks
swiftc -target "$target" -module-cache-path .build/modules Sources/{Provider,Sentence}.swift Tests/NetworkChecks.swift -o .build/network-checks
.build/network-checks
if [[ ${1:-} == --panel ]]; then
    swiftc -target "$target" -module-cache-path .build/modules Sources/{Lexicon,Popup,SentenceCard}.swift Tests/PanelChecks.swift -o .build/panel-checks
    .build/panel-checks
fi
if [[ ${1:-} == --preview ]]; then
    swiftc -target "$target" -module-cache-path .build/modules Sources/{Lexicon,Popup,SentenceCard}.swift Tests/Preview.swift -o .build/preview
    .build/preview
fi
