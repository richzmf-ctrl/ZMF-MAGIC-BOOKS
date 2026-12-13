# Building ZMF Magic Books

No Mac, Windows PC, paid service or external AI server is needed: GitHub Actions' hosted macOS
runners compile everything.

## Workflows

| Workflow | File | Trigger | Output |
|---|---|---|---|
| iOS CI | `.github/workflows/ios-ci.yml` | push to `main`/`claude/**` (source paths only), PRs, manual | Core unit + acceptance tests, real llama.cpp inference test, app compile check |
| Build unsigned IPA | `.github/workflows/build-unsigned-ipa.yml` | manual, push to source paths, `v*` tags | Artifact `ZMFMagicBooks-V0.1.0-unsigned` → `ZMFMagicBooks-V0.1.0-unsigned.ipa` |
| Build signed IPA | `.github/workflows/build-signed-ipa.yml` | manual only | Artifact with an installable signed IPA (needs your Apple secrets) |

Path filters keep documentation-only commits from spending macOS minutes. macOS minutes on
private repositories are billed at a multiplier against the free allowance; run the signed workflow
only when you need an installable build.

## Steps the unsigned build performs

1. Select the newest Xcode 26 (falls back to Xcode 16) — `scripts/select-xcode.sh`.
2. `brew install xcodegen` and `xcodegen generate` from `project.yml`.
3. Resolve Swift packages (llama.cpp XCFramework `b13000`, checksum pinned in `Packages/MagicBooksLlama/Package.swift`).
4. `xcodebuild -scheme ZMFMagicBooks -configuration Release -destination generic/platform=iOS CODE_SIGNING_ALLOWED=NO build`.
5. Copy `ZMFMagicBooks.app` into `Payload/` and zip → `build/ipa/ZMFMagicBooks-V0.1.0-unsigned.ipa`.

All of this is `scripts/build-unsigned-ipa.sh`, which also runs on any Mac with Xcode 16+.

## Download the artifact

Actions → the run → **Artifacts** → `ZMFMagicBooks-V0.1.0-unsigned`. GitHub zips artifacts, so unzip
once to get the `.ipa`.

## Testing locally on a Mac (optional)

```sh
cd Packages/MagicBooksCore && swift test          # engine, astronomy, archive, exports, acceptance
MAGICBOOKS_TEST_GGUF=/path/model.gguf swift test --package-path Packages/MagicBooksLlama
```

The llama.cpp XCFramework ships iOS-device and macOS slices only, so the app builds for real
iPhones (`generic/platform=iOS`), not the Simulator.
