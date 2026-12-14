# ZMF Magic Books — The Chronicles of Destiny

**V0.1.0 — The Living Book Update** · ZMF Technologies · native iOS (SwiftUI) · bundle `com.zmf.magicbooks`

> Every person has a story. Every day has a chapter. The future is still unwritten.

ZMF Magic Books is an on-device AI library. Each registered, consenting person has their own
series of daily novels. Every calendar day is a chapter, written **before** its date by a local
language model running on the iPhone. Each chapter has 1–5 labelled predictions:

| Layer | What it is | Counted for accuracy? |
|---|---|---|
| **One — Evidence-based forecast** | Built only from recorded plans, routines, calendar items, anniversaries and confirmed history | Yes (only advance forecasts) |
| **Two — Horoscope interpretation** | Symbolic themes from real astronomical positions | No — creative lens, not science |
| **Three — Unwritten future** | Invented scenes, dialogue and fictional characters | No — fiction |

The app never claims to see the future, guarantee relationships, or say what a real person feels.

## What is in the repository

```
App/                     SwiftUI iOS app (Library, Destiny, People, Production, Settings)
  Sources/AI/            Apple Foundation Models backend, Model Manager (download/import/verify/benchmark)
  Sources/Services/      Notifications, BackgroundTasks, EventKit, Face ID, AES-GCM backups,
                         audiobook narration, procedural covers/portraits, PDF renderer
  Sources/Views/         Page-curl reader, birth-chart wheel, constellation graph, queue, exports…
Packages/MagicBooksCore  Platform-neutral engine (pure Swift, unit-tested):
  Model/                 People, CharacterDNA, relationships, books, volumes, predictions, jobs
  Astro/                 ZMF Astra: Sun/Moon (Meeus), planets (JPL Standish), houses, phases,
                         retrogrades, eclipses, Chinese zodiac, numerology, horoscopes, synastry
  Engine/                J.A.R.V.I.S. coordinator & 20 agents, forecasting, genre, DestinySync,
                         Ripple, Cupid arcs, Future Vault queue, Reality Anchor, Multiverse
  Archive/               SHA-256 hash-chained Destiny Archive + accuracy vs baseline
  Export/                EPUB 3, DOCX, Markdown, plain text, JSON (pure-Swift ZIP writer)
  Import/                ICS calendar files, GEDCOM family trees, offline gazetteer
Packages/MagicBooksLlama llama.cpp (pinned b13000 XCFramework, SHA-256 checked) GGUF engine:
                         Metal, chat templates, KV prompt caching, JSON grammar, streaming, cancel
.github/workflows/       ios-ci.yml · build-unsigned-ipa.yml · build-signed-ipa.yml
project.yml              XcodeGen spec (the .xcodeproj is generated in CI)
docs/                    BUILD, SIGNING, MODELS, PRIVACY, ARCHITECTURE, ACCEPTANCE, LIMITATIONS
```

## Quick start (no Mac needed)

1. Push to GitHub. **Actions → Build unsigned IPA** produces `ZMFMagicBooks-V0.1.0-unsigned.ipa`.
2. An unsigned IPA cannot be installed on a standard iPhone. Sign it — see [docs/SIGNING.md](docs/SIGNING.md)
   (the **Build signed IPA** workflow does this with your Apple certificate and profile stored as GitHub Secrets).
3. On the iPhone: register a person, confirm consent, choose **Apple Intelligence** (iOS 26, iPhone 16 Pro) or
   download a GGUF model in **Settings › Model Manager**, then tap **Generate All Upcoming Chapters**.

See [docs/BUILD.md](docs/BUILD.md), [docs/MODELS.md](docs/MODELS.md), [docs/PRIVACY.md](docs/PRIVACY.md),
[docs/ACCEPTANCE.md](docs/ACCEPTANCE.md) and [docs/LIMITATIONS.md](docs/LIMITATIONS.md).

## The Living Storybook

**Library › Open the Storybook** opens an enchanted book that writes each chapter before your eyes: the
local model's prose appears in ink, word by word, with an illuminated drop cap and candlelight. In the
default *Living storybook* style, each person's days are retold as an original fairy tale set in their own
invented realm, with the person as its hero (for example "Avery the Brave"). Chapter one begins "Once upon a time".
Switch to *Modern novel* in Settings › Story style. If the book isn't writing, see [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md).

## Default story

Stories begin **December 15, 2026** (configurable globally and per collection before its first chapter).
Chapter 1 = Dec 15, Chapter 2 = Dec 16, … indefinitely; Book 1 covers Dec 15, 2026 – Jan 13, 2027,
Book 2 Jan 14 – Feb 12, 2027, and so on (30 chapters per volume). Chapters generated on or after their
date are marked **retrospective** (fiction / reconstruction, never an advance prediction).

## Privacy

Everything stays on the iPhone (Complete file protection, optional Face ID lock, optional AES-GCM
encrypted backups). No personal data is ever committed to this repository; tests use synthetic profiles.
