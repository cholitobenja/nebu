#!/bin/sh
# Recompila el binario nativo skydive-helper (Swift → bin/skydive-helper).
set -e
cd "$(dirname "$0")/.."
mkdir -p bin
swiftc -O -swift-version 5 helper/main.swift -o bin/skydive-helper
echo "OK: bin/skydive-helper"
