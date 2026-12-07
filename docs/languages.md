# App and feedback languages

Applies from app version 0.3.0. English stays the default; the learner can choose another language in **Settings → Language**. The choice is stored on the device (`settings.language`), changes the app at once, and is never exported or restored with a backup.

## Languages

`en` English (default), `ru` Russian, `es` Spanish, `pt` Portuguese, `fr` French, `de` German, `zh` Simplified Chinese, `ja` Japanese, `hi` Hindi, `ar` Arabic (right to left). The picker shows native names (`lib/ui/l10n.dart` → `appLanguages`).

## What the language changes

- All interface copy: `lib/l10n/app_<code>.arb`, generated into `lib/l10n/app_localizations*.dart` by `flutter pub get` / `flutter gen-l10n` (`l10n.yaml`). The generated Dart files are gitignored. ICU plurals use each language's CLDR categories.
- Prepared topics: `lib/data/topics/<code>.dart`, same ids and reference URLs as English. Code fragments in the Go topic stay literal in every language.
- Dates use `MaterialLocalizations.formatShortMonthDay`; layout uses directional paddings/alignment so Arabic mirrors.
- AI feedback: the app sends `language` with each check when it is not English (`HttpAssessmentService`). The backend (contract: `api-contract.md`) writes summary, explanations and the follow-up in that language through its trusted system prompt; quotations stay exact copies in their original language.
- The delayed-review question is stored in the language active when the attempt is submitted.

Existing sessions keep the text they were created with (title, source, questions, saved feedback). Switching language does not translate stored data, and a pending answer is checked in the language active at the moment of the check.

## Adding or changing a language

1. Add `lib/l10n/app_<code>.arb` with every key of `app_en.arb` and the same placeholders.
2. Add `lib/data/topics/<code>.dart` and register it in `lib/data/topics.dart`.
3. Add the code and native name to `appLanguages`, and the code, English name and local word for "the source" to `feedbackLanguages` in `backend/src/assessment.mjs`; update `api-contract.md`.
4. Deploy the backend before releasing an app that sends the new code: an older backend answers `invalid_input` for an unknown language.
5. `flutter test` checks key/placeholder parity, plurals, topic limits and every language on a 320×640 screen with 1.3× text.

## Known limits

- Translations of the interface and topics were machine-made and have not been reviewed by native speakers. Prepared topic translations were checked for completeness and code fidelity only.
- Feedback quality per language is unverified beyond three live samples (ru, zh, ar on 2026-11-05, see `release-qa.md`). The free model's semantic accuracy limits apply in every language.
- If the model leaks an internal source-unit id, the backend replaces it with a fixed local word for "the source"; in inflected languages the grammatical case can be wrong.
- Full-width sentence splitting in the backend also cuts after a closing quote such as `。」`, which can make a short quoted fragment its own evidence unit.
- `intl` is resolved through `flutter_localizations` (`intl: any` as Flutter documents); the exact version is fixed by `pubspec.lock`.
