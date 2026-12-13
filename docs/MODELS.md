# Local AI models

All writing is done by **one genuine local language model** shared by the 20 J.A.R.V.I.S. agents
(each agent is a different system prompt + task over the same model). There are no hidden templates
presented as AI: if no model is installed, chapter jobs wait in the **Waiting for Model** state.
No paid API, subscription or external server is used.

## Backends

1. **Apple Intelligence (Foundation Models, iOS 26+)** — built in on iPhone 16 Pro when Apple
   Intelligence is enabled. No download. Selected automatically when available.
2. **llama.cpp (GGUF, Metal GPU)** — via the official llama.cpp XCFramework (release b13000, SHA-256
   pinned). Supports streaming, chat templates embedded in the GGUF, KV-cache prompt prefix reuse,
   JSON-grammar–constrained output, cancellation, unload under memory pressure.

Core ML is not used in V0.1.0 (optional per the specification).

## Model Manager (Settings › Model Manager)

Catalog (Q4_K_M quantisations, 1B–3B):

| Model | Size | RAM | Licence |
|---|---|---|---|
| Qwen2.5 1.5B Instruct | ~1.1 GB | 4 GB+ | Apache-2.0 (used by CI test) |
| Llama 3.2 1B Instruct | ~0.8 GB | 4 GB+ | Llama 3.2 Community |
| SmolLM2 1.7B Instruct | ~1.1 GB | 4 GB+ | Apache-2.0 |
| Gemma 2 2B Instruct | ~1.7 GB | 6 GB+ | Gemma Terms |
| Llama 3.2 3B Instruct | ~2.0 GB | 8 GB | Llama 3.2 Community |
| Qwen2.5 3B Instruct | ~2.1 GB | 8 GB | Qwen Research (non-commercial) |

Features: download with progress (from Hugging Face; an optional HF token is kept in the Keychain
for gated repos), **import** any `.gguf` from Files, GGUF magic-header validation, streaming SHA-256
checksum (computed and shown — the catalog does not ship invented checksums), delete, switch
(one model loaded at a time), storage usage and limit, device compatibility (RAM, free disk,
thermal state, Low Power Mode) and a tokens-per-second benchmark.

## Device behaviour

- Generation pauses when Low Power Mode is on or the device is thermally serious/critical, and resumes later.
- Jobs checkpoint after every stage; a crash or termination resumes from the last checkpoint (**Interrupted → Recovered**).
- Background generation uses `BGProcessingTask`; iOS decides when it runs. Open the app or tap
  *Generate All Upcoming Chapters* to guarantee progress.

## CI verification

`ios-ci.yml` downloads Qwen2.5-1.5B-Instruct Q4_K_M (cached) and runs `MagicBooksLlamaTests` on a
macOS runner with real llama.cpp inference: text generation, JSON grammar output, benchmark and a
real "Chapter One" generation through the full DestinyEngine pipeline.

Observed on GitHub's hosted macOS runner (3 vCPU, paravirtual GPU), Qwen2.5-1.5B Q4_K_M: about
3 tokens/s on CPU and about 1 token/s on the virtual Metal device, so CI runs on CPU and a Quick-length
Chapter One takes roughly 20 minutes there. An iPhone 16 Pro's real GPU is far faster; use the
in-app benchmark for actual numbers on your device.
