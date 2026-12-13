# Privacy statement

- **On-device only.** Profiles, books, predictions, photos and the archive are stored in the app's
  container with iOS *Complete* file protection. Nothing is uploaded; the only network use is
  downloading a model you choose.
- **Consent first.** A person's chapters are not generated until consent is confirmed in their
  profile. Romance storylines require explicit opt-in and an adult (18+). Crossover appearances,
  calendar evidence, reference photos and audiobook narration each have their own switch.
- **No surveillance.** The app never researches, tracks or identifies people. It uses only what
  you enter, import (ICS calendar file, GEDCOM tree, EventKit with permission) or confirm.
- **Never inventing facts.** Missing fields stay empty; unknown birth times are never guessed;
  fictional characters and fictional relationships are labelled as fiction.
- **Lock & keys.** Optional Face ID / passcode app lock. Secrets (e.g. Hugging Face token) live in
  the Keychain.
- **Backups.** Encrypted backups use PBKDF2-SHA256 (310,000 rounds) + AES-GCM with your password.
- **Delete & export.** Delete a person (their archive payloads are redacted while keeping the hash
  chain verifiable), a collection, or everything. Export your whole library as JSON.
- **Sharing.** Books leave the device only when you use the share sheet yourself.
- **Repository hygiene.** No personal data in source code or GitHub; tests use synthetic profiles.

The Destiny Archive is *tamper-evident*, not tamper-proof: anyone with full device access could
rewrite the whole chain. The app says so on the archive screen.
