# vuse API contract v1

This is the integration contract between the Flutter owner (Codex) and backend owner (Claude). Backend-only implementation may change internally. Coordinate any public contract change before making it. All product strings are English.

## Health

`GET /health` returns HTTP 200 and JSON with `status: "ok"` when the service can accept requests. Do not expose credentials, prompt contents, account IDs or raw upstream errors. Distinguish readiness from provider health; do not spend inference quota for a health check.

When the Worker vars `VUSE_APP_LATEST_VERSION` (`X.Y.Z`) and `VUSE_APP_DOWNLOAD_URL` (an `https://github.com/egorb2302/vuse-releases/...` URL, no port, userinfo, query or fragment) are both valid, the 200 body also carries `"app": { "latestVersion": "X.Y.Z", "downloadUrl": "..." }`. App 0.10.0 and later read it once when Settings opens and show "Update available" for a newer version; older apps ignore it. Invalid or missing vars omit the field. Bump `VUSE_APP_LATEST_VERSION` in `backend/wrangler.jsonc` and redeploy after each public release.

Added 2026-11-05 (backward compatible): the body also has `signIn: true|false`, whether Google sign-in is configured.

## Google sign-in (added 2026-11-05, app 0.6.0)

`POST /auth/google`, `Content-Type: application/json`, no `Authorization` header, body exactly `{"idToken": "<Google ID token>"}` (at most 8 KiB). The token comes from Android Credential Manager "Sign in with Google" with the web OAuth client as `serverClientId`. The server verifies it (RS256 against Google's JWKS; issuer `accounts.google.com`; audience = `GOOGLE_WEB_CLIENT_ID`; authorized party in `GOOGLE_ANDROID_CLIENT_IDS` when set; expiry) and answers HTTP 200 `{"sessionToken": "vuse1.…", "expiresAt": "<ISO-8601 UTC>"}`. The session lasts 30 days and identifies only a random-looking account key derived from the Google subject; the server stores and logs no Google id, email or name. Failures: `invalid_input` / `invalid_json` 400, `input_too_large` 413, `json_required` 415, `invalid_id_token` 401, `origin_not_allowed` 403, `auth_unavailable` 503 (Retry-After 30), `service_not_configured` 503 when sign-in is not configured.

## Assessment

`POST /assess`, `Content-Type: application/json`. Remote deployment requires a backend access credential, passed as `Authorization: Bearer <credential>`: either the owner's `VUSE_GATEWAY_TOKEN` (scoped to the personal alpha, distinct from the provider key) or a session token from `/auth/google`. A session check first takes a per-account daily slot (`VUSE_USER_DAILY_LIMIT`, one check at a time per account) and then the shared daily slot; the owner token uses only the shared slot. Per-account exhaustion uses the same `local_quota_exhausted` 429 and `provider_busy` 503 codes. An expired or unknown session is `access_denied` 401. Define the exact personal-alpha limitations in the backend README. Local loopback development can run without remote authentication.

Exact request fields:

```json
{
  "goal": "The current question or learning objective",
  "source": "The short reference passage",
  "answer": "The learner's own explanation"
}
```

- Optional `language` (added 2026-11-05, backward compatible): one of `en`, `ru`, `es`, `pt`, `fr`, `de`, `zh`, `ja`, `hi`, `ar`. Omitted means `en`, the original behavior. It selects the language of `summary`, `explanation`, `followUp.question` and `followUp.purpose`; quotations stay exact copies in their original language. Any other value is `invalid_input`. The value is placed only in the trusted system prompt, never in the learner data record. The Flutter app sends it only when the selected app language is not English.
- Optional `audience` (added 2026-12-06 for app 0.11.0, backward compatible): only `beginner`; any other value, including null, is `invalid_input`. It appends plain-words guidance to the trusted system prompt (claims are judged as usual; the summary names one technical term the learner left unexplained, or says the explanation stayed plain, and the follow-up asks to explain that term). With it, the learner data record also carries `wordsNotInSource`: up to 12 answer words of 5+ letters whose stem the source never uses, computed by the server as a hint for the model. Without it the prompt and data record are unchanged. The response shape is unchanged.
- goal: 1–800 characters after trimming. This includes an AI follow-up question of up to 600 characters.
- source: 30–12000 characters after trimming.
- answer: 1–6000 characters after trimming. A short meaningful answer such as `nil` is allowed.
- Reject extra fields including client-selected model, provider URL or price. Bound incoming UTF-8 bytes and the time to receive them before retaining any active slot.

Successful HTTP 200 body:

```json
{
  "assessment": {
    "summary": "Short source-relative overview",
    "findings": [
      {
        "kind": "correct",
        "answerQuote": "Exact nonempty substring of the submitted answer",
        "explanation": "Why this observation follows from the reference",
        "evidenceQuote": "Exact nonempty contiguous source substring"
      }
    ],
    "followUp": {
      "question": "One focused question, without its full answer",
      "purpose": "What the question checks"
    }
  },
  "model": "google/gemma-4-26b-a4b-it",
  "groundedIn": "provided_source",
  "actualCost": 0.00008
}
```

- summary: 1–500 characters.
- findings: 1–5 items; generation may target 1–3.
- kind: `correct`, `revise`, `unverified`.
- answerQuote: exact answer substring, 1–800 characters.
- explanation: 1–1000 characters.
- evidenceQuote: for correct/revise, exact contiguous source substring, 1–1500 characters. For unverified, exactly an empty string. Source alignment does not certify source truth or semantic entailment.
- followUp.question: 1–600 characters. One focused question, no answer leakage.
- followUp.purpose: 1–400 characters.
- model and groundedIn are informational. Since 2026-11-07 (paid route, owner decision) model is the one server-pinned paid model, `google/gemma-4-26b-a4b-it`, and actualCost is the provider cost in USD that the server counted against its daily spend cap: the provider-reported cost, or an upper bound at the price caps when the provider did not report one (so it can exceed the real charge). Earlier free-route responses carried 0 or null. Price enforcement happens before inference (catalog check and request price caps). The Flutter app does not accept invented citations merely because the server supplied them: it rechecks substrings.
- The current backend sends server-numbered source units to the model and hydrates source quotes itself. Keep this or provide equally strict provenance. Internal evidenceId is not part of the app contract.

## Failures

All failures return `{ "error": { "code": "stable_machine_code" } }`, optionally an English user-safe message. Do not forward upstream raw responses or secret-bearing exceptions.

- 400 invalid_input / invalid_json
- 401 or 403 access denied (remote service)
- 413 input_too_large
- 415 json_required
- 429 quota_exhausted or local_quota_exhausted for exhausted quotas: `local_quota_exhausted` is the service's daily check count (shared or per-account); `quota_exhausted` is the service's daily spend cap (`VUSE_DAILY_SPEND_LIMIT_USD`), the provider key's credit limit or balance (upstream 402), or a provider daily request quota. Both carry Retry-After when known.
- 503 provider_unavailable / provider_busy / model_unavailable / catalog_unavailable. `model_unavailable` (no endpoint of the pinned model within the price caps with structured outputs, or the model is gone) replaced `free_model_unavailable` on 2026-11-07. Apps up to 0.9.0 map it to their generic "unavailable" message until the next APK.
- 502 invalid_assessment / invalid_finding / invalid_evidence / invalid_follow_up / provider_incomplete

## Checks-left headers (added 2026-11-07, app 0.8.0)

Additive response headers; older apps ignore them and the JSON bodies are unchanged.

- `x-vuse-checks-left`: integer, how many more checks this caller can start today. For a signed-in user it is the smaller of the personal remainder (`VUSE_USER_DAILY_LIMIT`) and the shared remainder (`VUSE_DAILY_LIMIT`); for the owner access code it is the shared remainder. Sent on 200, on failures after inference started, and as `0` on `local_quota_exhausted` and `quota_exhausted` (since 2026-11-07 this includes a refusal because the daily spend cap is reached and an upstream 402). The count does not predict when the spend cap will close the day. A snapshot, not a promise: other callers spend the shared pool.
- `x-vuse-checks-reset`: ISO UTC time of the next UTC midnight, sent with `x-vuse-checks-left`.
- `x-vuse-check-spent`: `1` when the request consumed a check (200, or a failure after inference started), `0` when the reservation was refunded because no inference was attempted. Absent when no reservation was made (validation, auth or quota refusals).

The app keeps the latest valid snapshot (`checkQuota` in `lib/data/assessment_client.dart`), ignores malformed or out-of-range values (negative, above 10000, a reset time in the past or more than two days ahead) and shows "About N checks left today" while the snapshot is before its reset time.

Do not label all upstream 429s as exhausted user quota. Global provider saturation may occur while the account still has credit. Respect Retry-After and use bounded retries only when appropriate. The paid route (Egor, 2026-11-07: «модель можешь выбрать gemma тогда, с лимитом трат») stays on the one pinned model under the price caps (0.10 / 0.35 USD per million prompt / completion tokens) and the daily spend cap; never fall back to another model or raise a cap without Egor's word.

## Deployment boundary

The backend must be HTTPS, deny unconfigured/unauthorized remote access, and enforce a persistent personal-alpha request budget and daily spend cap before inference. Secrets are runtime-only. No user passages or answers in application logs. The existing VPS is out of scope. Prepare a free-plan-compatible Cloudflare deployment; final integration/deployment is coordinated with Codex after review. Do not activate paid plans or publish from this handoff independently.
