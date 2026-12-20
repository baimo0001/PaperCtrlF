#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build/checks
if [[ ! -s Resources/反应工程示例.pdf ]]; then swift Scripts/Assets.swift; fi
swiftc -O -whole-module-optimization -target "$(uname -m)-apple-macos14.0" Sources/*.swift Tests/Checks.swift -o build/checks/Checks
build/checks/Checks "$@"
