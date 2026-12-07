# vuse

[![CI](https://github.com/egorb2302/vuse-app/actions/workflows/ci.yml/badge.svg)](https://github.com/egorb2302/vuse-app/actions/workflows/ci.yml)

**Learn by explaining.** vuse is an Android app that checks whether you really understand something. You read a short passage, explain it in your own words, and an AI compares your explanation with the source: it quotes what matches, what is missing and what the passage does not support. Later you come back and explain it again from memory.

[**Download the latest APK**](https://github.com/egorb2302/vuse-releases/releases/latest/download/vuse.apk) · [Releases](https://github.com/egorb2302/vuse-releases/releases) · [Landing page](https://vuse-app.pages.dev)

<p>
  <img src="docs/screenshots/welcome.png" width="200" alt="Welcome screen explaining the four steps">
  <img src="docs/screenshots/today.png" width="200" alt="Today screen with the next passage to explain">
  <img src="docs/screenshots/read.png" width="200" alt="A short passage to read before explaining it">
  <img src="docs/screenshots/catalog.png" width="200" alt="Topic catalog with Wikipedia topics">
</p>

## Product

The method comes from learning research: retrieval practice (recall before rereading), the Feynman technique (explain it simply) and spaced review. The app turns it into a loop:

1. **Pick a passage**: a built-in sample, one of about 1,000 Wikipedia topics in the app language, a text shared from another app, or your own topic file (Markdown, text or JSON).
2. **Explain it** in your own words, typed or dictated.
3. **Get grounded feedback.** Every finding quotes your exact words and the exact sentence of the source that supports it. A claim the source does not cover is marked *unverified*, never invented as a mistake.
4. **Act on it**: answer one follow-up question, revise, apply the idea to a new example, or compare your answer with the source yourself.
5. **Come back** when you choose; a reminder and a home-screen widget bring the passage back.

Decisions behind it:

- **Offline-first and private.** The library lives on the phone (SQLite). Reading, writing, history, notes and backups work without an account. Only the AI check needs the network, and it sends just the passage, the question and the answer. No analytics.
- **Honest feedback over impressive feedback.** No mastery percentages. The app rejects any AI response whose quotes are not exact substrings of the answer and the source, and says "saved, not checked yet" instead of showing a half-valid result.
- **Your data stays yours.** Automatic backup to a file you choose (for example on Google Drive), restore that never overwrites, Markdown export.
- **Ten languages** (en, ru, es, pt, fr, de, zh, ja, hi, ar with right-to-left layout). Feedback follows the app language.

## AI engineering

- **Model and cost.** One cheap paid model, `google/gemma-4-26b-a4b-it` via OpenRouter, chosen for price per check (about $0.0001). The server refuses to call it if the provider's listed price exceeds the caps (0.10 / 0.35 USD per million prompt / completion tokens), and a daily spend cap (0.50 USD) stops checks for everyone once reached. No silent fallback to another model.
- **Structured output.** The request uses a strict JSON schema; the source is split into numbered units, so the model cites evidence by reference instead of retyping it. The server validates the result and the app validates it again before showing anything.
- **Limits and fairness.** A Cloudflare Durable Object keeps per-user and global daily quotas and caps concurrent checks. Users see how many checks are left; when the service is busy the app honours `Retry-After` and keeps the answer saved.
- **Keys never ship.** The provider key exists only as a server secret. The app signs in with Google; the server verifies the Google ID token and issues its own short-lived session token.
- **Evaluation.** `backend/scripts/evaluate.mjs` runs a fixed set of answer cases (misconceptions, correct paraphrases, claims the source does not cover, a prompt-injection attempt) against the live route and checks each verdict against the findings it must and must not contain, so a model or prompt change can be compared before it ships.

## Architecture

```mermaid
flowchart LR
  subgraph Phone["Android phone"]
    UI["Flutter UI<br/>Material 3, 10 locales"] --> DB[("SQLite library")]
    UI --> Native["Kotlin: reminders, widget,<br/>read aloud, file picker, Google sign-in"]
    DB --> Backup["Backup file<br/>(Drive or local)"]
  end
  UI -- "check: passage, question, answer" --> Pages["Cloudflare Pages<br/>proxy"]
  UI -- "article text" --> Wiki["Wikipedia API<br/>CC BY-SA"]
  Pages --> Worker["Worker: auth, validation,<br/>price check"]
  Worker --> Quota[("Durable Object<br/>quotas and spend")]
  Worker --> Model["OpenRouter<br/>Gemma 4 26B"]
```

| Part | Stack | Size |
| --- | --- | --- |
| App | Flutter 3.47, Dart 3.13, sqflite, Material 3 | ~18.7k lines of Dart |
| Android | Kotlin: notifications, home widget, TTS, document picker, Credential Manager | ~1.7k lines |
| Service | Cloudflare Pages + Worker + Durable Object (SQLite), Node 24 for local runs | ~1.3k lines |

## Quality

- **Tests**: 518 unit, widget and loopback-HTTP tests for the app (`flutter test`) and 127 for the service (`npm test` in `backend/`), including a bundled-Worker run in `workerd`. Live AI is never called in tests.
- **CI**: GitHub Actions runs formatting, `flutter analyze` and all tests for the app and the service on every push.
- **Accessibility**: screen-reader labels, large-text layouts tested down to 320 px wide at 2x text, Android Back and keyboard behaviour.
- **Releases**: 17 versions so far. Since 0.10 each APK is signed with a dedicated release key, published with its SHA-256 and the exact source commit, re-downloaded and verified, and installed over the previous version on an emulator to prove that data survives the update. The app shows an update notice when a newer version is out.
- **Reviews**: every change is reviewed by a second agent before it is merged, and review findings are fixed or recorded before a release.

## How it is built

vuse is built by Egor with a team of AI coding agents: Claude Code writes most of the code and Codex reviews it. Egor owns the product: what to build and in which order, the design direction, the model and spending limits, release calls, and acceptance on his own phone. The agents work from that direction and keep a written record of decisions, reviews and release evidence.

## Run it

Flutter 3.47.5, an Android SDK and a JDK.

```powershell
flutter pub get
flutter analyze
flutter test
flutter run --dart-define=VUSE_API_BASE=https://vuse-api.pages.dev --dart-define=VUSE_GOOGLE_CLIENT_ID=354814495001-cbuu9a90fn1f4a0d6m7g75rr0o53k9a5.apps.googleusercontent.com
```

Service: `cd backend && npm ci && npm test`. Local server without sign-in: `OPENROUTER_PAID_API_KEY=<your key> npm run dev`, then point a debug build at it.

Without `VUSE_API_BASE` everything except the AI check works; a service URL can also be set in Settings. Debug builds allow a loopback HTTP service for the emulator (`http://10.0.2.2:48671`).

## Docs

- [API contract](docs/api-contract.md) between the app and the service
- [Backup format](docs/backup-format.md) and restore policy
- [Languages](docs/languages.md)
- [Release notes](docs/releases/) for every version
