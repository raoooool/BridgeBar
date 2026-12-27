#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build/cache
swiftc -swift-version 5 -module-cache-path "$PWD/.build/cache" Sources/{Core,Wake,PortMonitor,Bonjour}.swift Tests/main.swift -o .build/check
.build/check
