#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build/checks
if [[ ! -s Resources/反应工程示例.pdf ]]; then swift Scripts/Assets.swift; fi
swiftc -parse-as-library -target "$(uname -m)-apple-macos14.0" Sources/*.swift App/Session.swift Tests/PreviewChecks.swift -o build/checks/PreviewChecks
build/checks/PreviewChecks
