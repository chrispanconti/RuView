#!/usr/bin/env bash
# Build the macOS CoreWLAN scan helper (ADR-025).
# Requires Xcode Command Line Tools: xcode-select --install
set -euo pipefail
cd "$(dirname "$0")"
swiftc -framework CoreWLAN -framework Foundation -O -o mac_wifi main.swift
echo "Built: $(pwd)/mac_wifi"
