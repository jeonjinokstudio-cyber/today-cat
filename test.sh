#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build
root=$(mktemp -d)
xcrun swiftc -swift-version 5 -target arm64-apple-macos14.0 -D TESTING -whole-module-optimization -Onone Sources/*.swift Tests/Checks.swift -o .build/checks
unset TODAYCAT_TRIAL_SECONDS
.build/checks "$root"
.build/checks "$root" --reload
TODAYCAT_TRIAL_SECONDS=3 .build/checks "$root/clock"
