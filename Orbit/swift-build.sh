#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
python3 Orbit/stage.py
FLAGS=(--build-system native -c release -j 4 --force-resolved-versions -Xswiftc -gnone -Xswiftc -file-prefix-map -Xswiftc "$PWD=/src/orbit" -Xswiftc -debug-prefix-map -Xswiftc "$HOME=/home/build")
nice -n 12 swift build "${FLAGS[@]}" --product omni
nice -n 12 swift build "${FLAGS[@]}" --product omni-pages
nice -n 12 swift build "${FLAGS[@]}" --product OrbitDesktop
