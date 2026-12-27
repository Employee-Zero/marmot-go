#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
python3 Orbit/stage.py
FLAGS=(--build-system native -c release -j 4 --force-resolved-versions -Xswiftc -gnone -Xswiftc -file-prefix-map -Xswiftc "$PWD=/src/orbit" -Xswiftc -debug-prefix-map -Xswiftc "$HOME=/home/build")
# Native dependencies include __FILE__ in diagnostics. Apply the same path
# mapping to their C and C++ objects as to Swift sources.
for compiler in -Xcc -Xcxx; do
  FLAGS+=("$compiler" "-ffile-prefix-map=$PWD=/src/orbit" "$compiler" "-ffile-prefix-map=$HOME=/home/build")
done
if [[ "${1:-}" == tests ]]; then
    # Build the test bundle and app products in one graph so SwiftPM does not compile the app twice.
    nice -n 12 swift build "${FLAGS[@]}" -Xswiftc -enable-testing --build-tests
else
    nice -n 12 swift build "${FLAGS[@]}" --product omni
    nice -n 12 swift build "${FLAGS[@]}" --product omni-pages
    nice -n 12 swift build "${FLAGS[@]}" --product OrbitDesktop
fi
