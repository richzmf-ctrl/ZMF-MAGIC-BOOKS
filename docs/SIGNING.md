# Signing and installing

**GitHub Actions does not bypass Apple code signing.** An unsigned IPA will not install on a normal
iPhone. You need one of:

- An **Apple Developer Program** membership (paid, yearly) → Development or Ad Hoc certificate + provisioning profile including your iPhone's UDID. Use the signed workflow below.
- A **free Apple ID** "personal team" → requires Xcode on a Mac (7-day profiles); or a third-party sideloading tool that re-signs the unsigned IPA with your Apple ID (outside this project's control; use at your own risk).

## Signed workflow secrets

Repository → Settings → Secrets and variables → Actions → New repository secret:

| Secret | Contents |
|---|---|
| `IOS_CERTIFICATE_P12_BASE64` | `base64 -i cert.p12` of your Apple Development/Distribution certificate **with private key** |
| `IOS_CERTIFICATE_PASSWORD` | Password of that `.p12` |
| `IOS_PROVISIONING_PROFILE_BASE64` | `base64 -i profile.mobileprovision`, profile for `com.zmf.magicbooks` (or the bundle id you pass) |

Then Actions → **Build signed IPA** → Run workflow (optionally enter a different bundle id that
matches your profile).

The workflow: creates a temporary keychain, imports the certificate, installs the profile, extracts
the profile's entitlements, archives the app unsigned, signs embedded frameworks and the app with
those entitlements, verifies the signature, zips the IPA, uploads it, and **always deletes the
keychain and profile** at the end — even on failure.

Never commit certificates, `.p12`, `.mobileprovision`, private keys or passwords. `.gitignore`
blocks the common file types.

## Installing

Install the signed IPA with Apple Configurator (Mac), Finder/iTunes device sync, or a TestFlight
pipeline (not included in V0.1.0). On first launch of a development build, trust the developer in
Settings › General › VPN & Device Management.
