#!/usr/bin/env bash
# Selects the newest installed Xcode 26 (iOS 26 SDK, Foundation Models), else the newest Xcode 16.
set -euo pipefail
XC=$(ls -d /Applications/Xcode_26*.app 2>/dev/null | sort -V | tail -1 || true)
if [ -z "${XC}" ]; then XC=$(ls -d /Applications/Xcode_16*.app 2>/dev/null | sort -V | tail -1 || true); fi
if [ -n "${XC}" ]; then sudo xcode-select -s "${XC}/Contents/Developer"; fi
xcodebuild -version
swift --version
