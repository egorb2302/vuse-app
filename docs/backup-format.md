# vuse backup format and restore policy

Applies from app version 0.2.0. Export and restore are local and offline; no account, server or AI call is involved.

## File format (schema version 2 from 0.8.0)

Export writes one UTF-8 JSON object:

```json
{
  "schemaVersion": 2,
  "product": "vuse",
  "exportedAt": "2026-11-07T08:00:00.000Z",
  "sessions": [ { "schemaVersion": 2, "id": "1762326000123456", "...": "LearningSession.toJson()" } ]
}
```

Version 2 (app 0.8.0) adds, per session, `status` (`active`, `finished`, `archived`) and `pinned` (bool), the stages `saved` (the last answer was kept without an AI check) and `complete` (the path is done, nothing scheduled), and per attempt `selfCheck` (null or `{marks: [{quote, mark: covered|missed|different}], note, at}`; every quote is an exact substring of the session source) and `disputes` (`[{finding, mark: disagree|unclear}]`, indices into that attempt's findings, unique). In version 2 an earlier attempt may have no feedback (saved without a check) and an explanation may be repeated after the first attempt. Reviews are no longer scheduled automatically; `reviewAt` exists only when the learner asked for a review.

Version 1 files and v1 session payloads (0.1.0–0.7.0) still restore with the v1 rules and defaults (`status` active, `pinned` false, no self-check, no disputes); a v1 envelope may not contain v2 sessions or the v2 stages. Apps before 0.8.0 reject a version 2 file with the "newer version" message and change nothing. A v1 backup of a session equals the same session stored by 0.8.0, so restoring an old file over an upgraded library reports it as already on this device.

Two optional session keys arrive with app 0.11.0 and need no schema bump: `audience` (only `"beginner"`, the "For a beginner" framing sent with checks) and `basedOn` (the id of the session this one was created from by "Edit as a new version"; it must match the session id rule and differ from the session's own id). Both are written only when set, so a session without them is byte-identical to 0.10.x output. On restore an absent or null value is accepted; any other `audience` or an invalid `basedOn` rejects the file. A `basedOn` target that is not in the library is not an error; the link is simply hidden. Apps before 0.11.0 ignore both keys when restoring.

An optional top-level key `importedTopics` arrives with app 0.14.0 and needs no schema bump: the topics the learner imported into the catalog (Your topics), as an array of `{title, text, question?, category?, url?}`, written only when there are any. Restore validates each entry with the topic file rules (title 80, text 30–12000, question 300, category 40, http(s) URL or nothing), drops invalid entries without rejecting the file, and merges the rest into Your topics by title and text, never replacing or removing a topic, up to the 300-topic limit. The restore preview counts the new topics, so a file holding only topics can be restored too. The automatic backup writes the topics and is refreshed when they change; choosing an existing backup file that holds topics missing on this device is refused as `unrestored`, like missing sessions. Apps before 0.14.0 ignore the key.

Session payloads are `LearningSession.toJson()` (`lib/domain/learning_session.dart`). Settings, the service URL and the access code are never written. Restore reads only the documented session fields and ignores anything else in the file, including any `settings`, `apiBase` or `gatewayToken` keys; such content is never stored, shown or logged.

Legacy defaults accepted on restore, matching `LearningSession.fromJson`: missing or null `sourceLabel` → `Your material`, `sourceUrl` → empty, attempt `prompt` → empty. A UTF-8 byte-order mark is tolerated.

## Validation before any write

The whole file is decoded and validated first (`decodeBackup` in `lib/data/backup.dart`). Any failure rejects the entire file with a fixed English message; nothing is written. `LearningSession.fromJson` is not used as the validator.

| Item | Limit or rule |
|---|---|
| File size | 16 MiB (enforced natively while streaming and again in Dart) |
| Sessions per file | 2000; IDs unique within the file |
| Attempts per session | 500 |
| One stored session | 1 MiB of UTF-8 JSON after normalization (Android's default cursor window holds about 2 MB per row; a larger row would make the whole library unreadable) |
| Session ID | `[A-Za-z0-9_-]{1,64}`; never changed on restore |
| title / goal / transferQuestion | non-blank; 200 / 800 / 800 UTF-16 units |
| source | non-blank, 12000 |
| sourceLabel / sourceUrl | 200 / 2048 |
| draft | 6000, may be empty |
| attempt text / prompt | non-blank 6000 / 800 (prompt may be empty) |
| Timestamps | `YYYY-MM-DDTHH:MM:SS[.f{1,6}]Z`, real calendar values, years 1970–9999 |
| Text | no unpaired UTF-16 surrogates |
| Envelope | `product == "vuse"`, integer `schemaVersion` 1 or 2 (higher → "newer version" message) |
| Session version | integer `schemaVersion` 1 or 2, never above the envelope's |
| sourceLabel / sourceUrl content | may be empty |
| self-check | at most 300 marks; quote non-blank, 1500, in the source; note 1000; no extra keys |
| disputes | finding index in range of that attempt's findings, unique, attempt must have feedback |

State consistency, derived from the domain state machine:

- No attempts → `explaining`. The first attempt is an `explanation`. v1 only: `explaining` if and only if there are no attempts, and the first attempt is the only `explanation`.
- The last attempt has no feedback while `stage == awaitingFeedback` or `saved`, and has feedback while `stage == feedback`; v2 `followUp` requires an AI follow-up question on the last attempt. v1 only: every other attempt has feedback.
- `saved` and `complete` stages, `status`, `pinned`, `selfCheck` and `disputes` exist only in v2 sessions.
- Top-level `feedback` equals the feedback of the latest checked attempt, or is null when no attempt is checked. This keeps the valid v0.1.0 state where a newer attempt is pending while the shown feedback belongs to the previous one.

Feedback is revalidated against its own session source and attempt answer with the app's `validateFeedback` rules plus the backend's exact-key contract (`summary`, `findings[kind, answerQuote, explanation, evidenceQuote]`, `followUp[question, purpose]`). Findings are never generated, repaired or marked as fresh checks. Pending answers stay pending until the user presses the normal check action.

## Merge policy

Restore never replaces the database and never overwrites a session.

- New ID → added.
- Same ID, identical content (canonical JSON with sorted keys) → skipped as already on this device.
- Same ID, different or unreadable local content → local session kept; reported as a conflict.

The preview (`planRestore`) shows these groups before anything is written. `restore` repeats the comparison inside one SQLite transaction and inserts only the new sessions there with plain `INSERT` in a batch, so a stale preview cannot cause an overwrite and any failure rolls back every insert. Restoring the same file again adds nothing.

## Android picker

`MainActivity.kt` exposes channel `dev.vuse.vuse/backup`, method `pick` with `maxBytes`. It opens `ACTION_OPEN_DOCUMENT` (`CATEGORY_OPENABLE`, MIME filter `application/json`, `text/plain`, `application/octet-stream`), needs no storage permission, reads the chosen document on a background thread and stops with `too_large` past the limit. Cancel returns null. No copy is written to app storage. Decoding runs in a background isolate.

## Automatic backup (from 0.5.0)

Settings → Automatic backup keeps one backup file up to date. The file has exactly the export format above, so it is restored with the normal Restore from a backup flow. Settings, the service URL and the access code are never written.

- Choosing: channel method `create` opens `ACTION_CREATE_DOCUMENT` (`application/json`, suggested name `vuse-backup.json`; the user picks the app or folder, e.g. Google Drive or Downloads). The app takes a persisted read/write grant for that single document (`takePersistableUriPermission`) and returns its URI, display name, provider label and size. Nothing is ever deleted when linking fails.
- Existing files are protected: the create dialog also lets the user tap an existing file and confirm overwriting it ("Replace file?"). The app always reads the chosen file first (channel method `read` on its own background thread, 16 MiB cap, 30 s timeout). Empty → used, unless the provider reported a size above 0 (then `unreadable`). A read failure is accepted only when the provider reported size 0. Not a vuse backup or larger than 16 MiB → `occupied`. A vuse backup with sessions missing on this device → `unrestored` (restore it first, then choose it again, or pick a new name). A vuse backup holding a newer version of a local session → `diverged` (restore is insert-only and cannot import it, so only a new name helps). In every refusal nothing is written and the grant is released. So re-linking an old backup after Restore from a backup works, and a stale phone never overwrites a richer backup.
- State lives in one local `settings` row `autoBackup` (JSON: `uri`, `name`, `place`, `savedAt`, `problem`, `failures`, `pending`), written as a whole, so a crash never leaves half a configuration. `savedAt` is the time the written snapshot was taken.
- Writing (`lib/data/auto_backup.dart`): every session save, every delete (one session or all, from 0.8.0) and every restore that adds sessions marks the library as changed and persists `pending: true`. A delete while automatic backup is stopped as `tooLarge` writes at once (deleting is a likely way out of that state); while it is stopped as `lost` nothing is written. The whole library is written 15 s after the last change while the app is in the foreground, 1 s after a change while it is not, and at once when the app becomes inactive, hidden or paused (inactive comes first when the user leaves with Back, before an older Android destroys the activity). Writes are serialized; a change during a write schedules another one and keeps `pending`. On start, a write is scheduled when `pending` is set, the last write failed, or a session changed after `savedAt`. Before writing, the library is checked against the restore limits (2000 sessions, 500 attempts or 1 MiB per session, 16 MiB file); a library restore would reject is reported as `tooLarge` instead of written. A native write that does not finish within 60 s counts as `failed`. Choose another file and Turn off stay usable while an automatic write runs; the first write after choosing a file and Back up now keep the controls busy until they finish or time out. Turning off clears the in-memory state before saving it, so a write finishing at that moment cannot switch the backup back on.
- Native write (`MainActivity.kt`, channel method `write`, single background thread): the app first checks that the persisted write grant still exists, opens the document with mode `wt`, falls back to `w` when the provider rejects `wt`, truncates through the file channel when a longer old file remains (a failed truncation is an error), and calls `sync`. No grant, `SecurityException`, or a document that no longer exists → `lost`; other I/O errors, including a temporary `FileNotFoundException` for a document that still exists → `failed`.
- States: `lost` (file moved or deleted through a document provider, or access removed) and `tooLarge` stop automatic writes and show a notice on Today and in Settings until the user chooses a file again, Back up now succeeds, or (for `tooLarge`) a delete makes the library fit. `failed` is shown in Settings and retried after the next change or when the app is left; after three failures in a row the Today notice appears too. Turning off releases the grant at once, clears the row and shows a short confirmation; the file stays where it is. Status changes are announced to TalkBack through live regions.
- Emulator evidence (API 37, 2026-11-05, release APK 0.5.0): picker → Downloads; a padded 21 KB file was rewritten to the exact 3.5 KB JSON; a draft change appeared after the idle delay and within 3 s of pressing Home; a raw `rm` of the file was recreated by the next write, while deleting it in the Files app gave the `lost` notice; reinstall → Restore from a backup with that file brought the latest draft back. Screens: `design/device/api37-release-0.5.0-auto-backup-*.png`.
- Not verified: Google Drive and Huawei document providers (Drive's SAF write and upload behaviour has no official documentation; the app reports a failed or lost write if Drive refuses it). Android Auto Backup stays disabled (`allowBackup="false"`): its schedule and status are invisible to the app, it depends on the Google transport, and the database also holds the access code.

## Known limits

- A library exported above 16 MiB cannot be restored in one file.
- The app itself does not cap attempts per session or stored session size. A session that grows past 500 attempts or 1 MiB (roughly 200+ typical attempts; unlikely under the 20-checks-per-day service limit) makes restore reject the whole file with the generic damaged-session message.
- Quote checks use plain substring search, so a deliberately crafted file near the size limit can keep "Reading the backup…" busy for a long time in the background isolate; the comparison with local sessions runs on the UI isolate. Neither affects stored data.
- Documents from cloud providers may need a connection to be downloaded by the provider; local files restore offline.
- If Android destroys the activity while the picker is open, that pick is reported as unreadable and must be repeated.
- Physical Huawei/OEM document providers are untested.
- Automatic backup encodes the whole library on the UI isolate once per write (and checks per-session size by encoding each session again); a library near the limits can cause a short pause.
- Automatic backup: a crash during a write can leave the file truncated; restore then rejects it as damaged and the next successful write repairs it. After a reinstall the persisted grant is gone, so turning automatic backup on again creates a new file next to the old one. Writes happen only while the app process runs; a change made just before Android kills the process is written on the next start.
