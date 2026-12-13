# Acceptance test (§31) — status

The acceptance suite runs in CI (`Packages/MagicBooksCore/Tests/MagicBooksCoreTests/AcceptanceTests.swift`)
with **synthetic profiles** and a **controlled test clock** (`TestClock`). Its language model is a
*scripted test double* (`ScriptedTestModel`), clearly labelled as not AI, so the pipeline logic can be
checked deterministically. Predictions produced in tests are flagged `isTestData` and are never
presented as real advance forecasts. Genuine model output is checked separately by
`MagicBooksLlamaTests` with a real GGUF model.

| §31 requirement | Covered by | Status |
|---|---|---|
| Two synthetic people, best friends, consent, Dec 15 2026 start | `testFullLivingDestinyCycle` | Automated |
| Clock set before Dec 15; Future Vault (7) plans chapters ahead | same | Automated |
| Each chapter generated before its date, 1–5 predictions, 3 layers labelled | same | Automated |
| Shared DestinySync event with both perspectives | same (Dec 17) | Automated |
| Persistent unwritten fictional character across chapters | same (Juniper Vale) | Automated |
| Advance clock, verify outcomes, revised & confirmed-history editions | same | Automated |
| Accuracy excludes fiction/vague; baseline comparison | same + `AccuracyReport` | Automated |
| Hash chain verifies; tampering detected | `testChainDetectsTampering` | Automated |
| EPUB/DOCX/Markdown/JSON exports | `testFullLivingDestinyCycle` | Automated (structure checked) |
| PDF export | app `PDFBookRenderer` (UIKit) | Compiles in CI; manual check on device |
| Multiverse alternative timeline | same | Automated |
| Interrupted job recovery | `testInterruptedGenerationRecovery` | Automated |
| Volume 2 after 30 chapters; retrospective marking | `testNewVolumeAfterThirtyChaptersAndRetrospectiveMarking` | Automated |
| No model → Waiting for Model, never fake text | `testNoModelMeansWaitingNotFakeText` | Automated |
| Romance only with consent and 18+ | `testConsentAndAgeGateRomance` | Automated |
| Library persists across relaunch | `testPersistenceRoundTrip` | Automated |
| Astronomy accuracy (Meeus examples, 2024 eclipses, phases, retrogrades, CNY) | `CoreTests` | Automated |
| Real local model writes a chapter | `testRealModelWritesChapterOne` | Automated (CI, CPU) |
| Reader page turns, audiobook, notifications, Face ID, background tasks | iOS app | Manual on device — not automatable without a simulator slice |
