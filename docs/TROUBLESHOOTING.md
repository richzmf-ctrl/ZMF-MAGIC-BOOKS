# When the book is not writing

Open **Library › Open the Storybook**. If the book is sealed, the page says why and offers a fix:

| What you see | Why | Fix |
|---|---|---|
| "Add someone in People" | No profiles yet | People › + |
| "Sealed until consent is confirmed" | Consent toggle is off | People › person › Consent › confirm |
| "The book needs a storyteller" | No AI model loaded | Tap **Wake the Storyteller**: uses Apple Intelligence if it is on, otherwise downloads a free model (Llama 3.2 3B on 8 GB iPhones). Keep the app open until the download finishes; the book then starts writing by itself. |
| "Story begins December 15" | Series start date is in the future | Tap **Begin … story today** (only before the first chapter) or wait |

Still stuck? **Settings › Test the storyteller** writes three sentences and reports the exact error.
**Production** shows each chapter job with its full log (tap *Full log*), which you can copy.

What the engine does on its own:
- If the model can't produce a structured outline, it asks for plain lines, then falls back to the day's
  recorded anchors. The prose is always written by the model.
- If a passage is declined (e.g. an Apple Intelligence guardrail), it retries with a gentler, shorter prompt.
- If the model is busy or rate-limited (common for Apple Intelligence in the background), the chapter
  pauses and resumes later without counting as a failure.
- Failed chapters get fresh attempts after 30 minutes, or immediately when you tap *Let the book write*.

Writing happens reliably only while the app is open; iOS decides when background time is granted.
