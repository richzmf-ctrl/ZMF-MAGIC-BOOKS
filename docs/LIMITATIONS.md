# Known limitations (V0.1.0)

- **Signing.** The unsigned IPA cannot be installed on a standard iPhone; signing requires an Apple
  account (see SIGNING.md). GitHub Actions cannot bypass this.
- **No Simulator build.** The official llama.cpp XCFramework has no iOS-Simulator slice, so the app
  targets real devices only and app-level UI tests are not run in CI.
- **Background generation is opportunistic.** iOS schedules `BGProcessingTask`s at its discretion
  (often while charging). The Future Vault buffer exists to absorb this; open the app to catch up.
  If a date arrives before its chapter was written, that chapter is generated retrospectively and
  clearly marked as fiction/reconstruction — predictions are never backdated.
- **Prose quality depends on the model.** 1–3B models write simpler prose than large cloud models;
  Extended/Deluxe lengths take minutes per chapter on device.
- **Astronomy precision.** Planetary positions use JPL Keplerian approximations valid 1800–2050
  (arc-minute level); the Moon uses a truncated Meeus series. Moon sign is flagged uncertain when
  the birth time is unknown and the Moon changes sign that day. Ascendant/houses need birth time,
  time zone and location.
- **Probabilities** appear only when at least 5 recorded observations exist (Laplace rule); otherwise
  predictions are qualitative.
- **No image-generation model.** Covers and "imaginary portraits" are procedural vector art; users
  may attach their own photos with consent.
- **Audiobook** uses Apple's offline speech voices; downloads are rendered audio files of those voices.
- **Gazetteer** covers about 50 major cities offline; otherwise enter latitude/longitude manually.
- **Tamper-evident, not tamper-proof** archive (see PRIVACY.md).
