# Architecture

```
SwiftUI app (App/)  ──►  AppModel (@MainActor)  ──►  DestinyEngine (actor, MagicBooksCore)
                                                     │   LibraryState ─► JSONFileStore (protected)
                                                     │   ForecastEngine · GenreEngine · HoroscopeEngine
                                                     │   DestinyArchive (SHA-256 chain)
                                                     ▼
                                               LanguageModel protocol
                                ┌──────────────────────┴───────────────────────┐
                    AppleFoundationModelEngine (iOS 26)              LlamaEngine (MagicBooksLlama)
```

## Daily pipeline (per person, per date)

`planVault` creates a `GenerationJob` for each missing date in the Future Vault window. `runQueue`
runs jobs sequentially; each stage checkpoints into `JobCheckpoint`:

1. Load profile & story-so-far → 2. evidence & sky snapshot → 3. forecast candidates
(plans, routines, anniversaries, birthdays, holidays, one horoscope theme) → 4. phrase predictions
(Forecaster agent, JSON) → 5. register predictions + archive (hash chained, timestamped before the
date) → 6. genre selection → 7. DestinySync shared events → 8. Cupid/arc development & fictional
characters (CharacterDNA) → 9. outline (Architect agent, JSON) → 10–N. sections written by the
Author agent, streaming → editor pass → continuity summary → volume/cover metadata → publish →
alternative timeline (Multiverse) → archive chapter hash → notifications.

Failures retry up to 3 times; cancellation marks the job *Interrupted*, recovered on next launch.

## Data

One JSON document (`library.json`) with UUID-keyed entities: people, characters, relationships
(documented vs fictional), collections, volumes, chapters, predictions (+ revisions), shared events,
ripples, arcs, confirmed events, jobs, archive, bookmarks, reading progress, settings.
