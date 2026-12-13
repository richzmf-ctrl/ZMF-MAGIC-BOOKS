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
# Sanity checks on what ships: the executable is arm64, llama.cpp is linked or embedded, Info.plist is right.
BIN="${APP}/$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "${APP}/Info.plist")"
lipo -info "${BIN}"
/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' -c 'Print :CFBundleShortVersionString' -c 'Print :MinimumOSVersion' "${APP}/Info.plist"
if [ -d "${APP}/Frameworks" ]; then ls "${APP}/Frameworks"; fi
if [ -d "${APP}/Frameworks/llama.framework" ] || nm -gU "${BIN}" 2>/dev/null | grep -q '_llama_model_load_from_file'; then
  echo "llama.cpp: present"
else
  otool -L "${BIN}" | grep -i llama || { echo "::error::llama.cpp runtime missing from the app"; exit 1; }
fi
unzip -l "${OUT}/ZMFMagicBooks-V${VERSION}-unsigned.ipa" | tail -1
