#!/usr/bin/env bash
# Builds the Release app for generic iOS devices with signing disabled and wraps it as an IPA.
set -euo pipefail
VERSION="${1:-0.1.0}"
OUT="build/ipa"
rm -rf build/DerivedData "${OUT}" && mkdir -p "${OUT}/Payload" build/logs
xcodegen generate
xcodebuild -project ZMFMagicBooks.xcodeproj -scheme ZMFMagicBooks -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  build 2>&1 | tee build/logs/xcodebuild-unsigned.log | grep -E 'error:|BUILD (SUCCEEDED|FAILED)' || true
grep -q 'BUILD SUCCEEDED' build/logs/xcodebuild-unsigned.log
APP=$(find build/DerivedData/Build/Products/Release-iphoneos -maxdepth 1 -name '*.app' | head -1)
test -d "${APP}"
cp -R "${APP}" "${OUT}/Payload/"
(cd "${OUT}" && zip -qry "ZMFMagicBooks-V${VERSION}-unsigned.ipa" Payload)
ls -la "${OUT}"
