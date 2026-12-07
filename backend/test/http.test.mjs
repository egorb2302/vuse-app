import test from 'node:test';
import assert from 'node:assert/strict';
import { AssessmentError } from '../src/assessment.mjs';
import { AuthError, createGoogleKeys, createSessions, verifyGoogleIdToken } from '../src/auth.mjs';
import { appRelease, bearerToken, createHandler, httpLimits, sameSecret } from '../src/http.mjs';
import { android, audience, googleSigner, jwksServer } from './google-fixtures.mjs';

const token = 'g'.repeat(43);
const input = { goal: 'Explain nil', source: 'A nil error means no error was returned by the function.', answer: 'nil' };
const result = { assessment: { summary: 'ok', findings: [{ kind: 'unverified', answerQuote: 'nil', explanation: 'Too short to check.', evidenceQuote: '' }], followUp: { question: 'What does nil mean here?', purpose: 'Checks meaning.' } }, model: 'nvidia/nemotron-3.5-super-vl:free', groundedIn: 'provided_source', actualCost: 0 };

function fakeQuota({ dailyLimit = 3, maxActive = 1 } = {}) {
  const state = { used: 0, active: 0, reserves: 0, releases: [], costs: [] };
  return {
    state,
    async reserve() {
      state.reserves += 1;
      if (state.active >= maxActive) return { ok: false, status: 503, code: 'provider_busy', retryAfter: 5 };
      if (state.used >= dailyLimit) return { ok: false, status: 429, code: 'local_quota_exhausted', retryAfter: 3600 };
      state.used += 1;
      state.active += 1;
      return { ok: true, ticket: `t${state.reserves}` };
    },
    async release(ticket, refund, cost) {
      state.active -= 1;
      if (refund) state.used -= 1;
      state.releases.push({ ticket, refund });
      state.costs.push(cost);
    },
  };
}

function setup({ assess, quota = fakeQuota(), requireAuth = true, gatewayToken = token, limits, app } = {}) {
  const logs = [];
  const deferred = [];
  const calls = [];
  const handler = createHandler({
    assess: assess ?? (async (value, options) => { calls.push(value); options.onInference(); return result; }),
    quota,
    gatewayToken,
    requireAuth,
    limits,
    app,
    log: (entry) => logs.push(entry),
    defer: (promise) => deferred.push(promise),
  });
  const handle = async (request) => {
    const response = await handler(request);
    await Promise.all(deferred.splice(0));
    return response;
  };
  return { handle, logs, quota, calls };
}

const post = (body, headers = {}) => new Request('https://api.test/assess', { method: 'POST', headers: { 'content-type': 'application/json', authorization: `Bearer ${token}`, ...headers }, body: typeof body === 'string' ? body : JSON.stringify(body) });

async function errorCode(response) {
  return (await response.json()).error?.code;
}

test('health reports readiness without spending inference and fails closed when unconfigured', async () => {
  let assessed = 0;
  const { handle } = setup({ assess: async () => { assessed += 1; return result; } });
  const health = await handle(new Request('https://api.test/health'));
  assert.equal(health.status, 200);
  assert.deepEqual(await health.json(), { status: 'ok', providerChecked: false, signIn: false });
  assert.equal(health.headers.get('cache-control'), 'no-store');
  assert.equal(assessed, 0);
  const missingToken = setup({ gatewayToken: 'short' });
  assert.equal((await missingToken.handle(new Request('https://api.test/health'))).status, 503);
  assert.equal(await errorCode(await missingToken.handle(post(input))), 'service_not_configured');
  const missingQuota = setup({ quota: null });
  assert.equal((await missingQuota.handle(post(input))).status, 503);
});

test('health announces the latest app release only when it is configured and points at the public releases repo', async () => {
  const download = 'https://github.com/egorb2302/vuse-releases/releases/latest/download/vuse.apk';
  const app = appRelease('0.10.0', download);
  assert.deepEqual(app, { latestVersion: '0.10.0', downloadUrl: download });
  const { handle } = setup({ app });
  assert.deepEqual(await (await handle(new Request('https://api.test/health'))).json(), { status: 'ok', providerChecked: false, signIn: false, app: { latestVersion: '0.10.0', downloadUrl: download } });
  for (const [version, url] of [
    [undefined, download], ['', download], ['0.10', download], ['0.10.0-beta', download], ['v0.10.0', download],
    ['0.10.0', undefined], ['0.10.0', ''], ['0.10.0', 'http://github.com/egorb2302/vuse-releases/releases/latest/download/vuse.apk'],
    ['0.10.0', 'https://github.com/egorb2302/vuse/releases/latest/download/vuse.apk'], ['0.10.0', 'https://github.com.evil.test/egorb2302/vuse-releases/x'],
    ['0.10.0', 'https://user@github.com/egorb2302/vuse-releases/x'], ['0.10.0', 'https://github.com:8443/egorb2302/vuse-releases/x'],
    ['0.10.0', `${download}?x=1`], ['0.10.0', `${download}#x`], ['0.10.0', `${download}#`], ['0.10.0', `${download}?`],
    ['0.10.0', 'https://github.com/egorb2302/vuse-releases/../vuse/x'], ['0.10.0', 'https://github.com/egorb2302/vuse-releases/%2e%2e/vuse/x'],
    ['0.10.0', 'https://GitHub.com/egorb2302/vuse-releases/x'], ['0.10.0', 'https://github.com\\egorb2302/vuse-releases/x'],
    ['0.10.0', `https://github.com/egorb2302/vuse-releases/${'a'.repeat(500)}`], ['0.10.0', 'not a url'],
  ]) assert.equal(appRelease(version, url), null, `${version} ${url}`);
  const { handle: plain } = setup();
  assert.equal('app' in (await (await plain(new Request('https://api.test/health'))).json()), false);
});

test('routing, method, origin, auth and media type are enforced before reading the body', async () => {
  const { handle, quota, calls } = setup();
  assert.equal((await handle(new Request('https://api.test/'))).status, 404);
  assert.equal((await handle(new Request('https://api.test/assess'))).status, 405);
  assert.equal((await handle(new Request('https://api.test/health', { method: 'POST', body: '{}' }))).status, 405);
  const browser = await handle(post(input, { origin: 'https://evil.test' }));
  assert.equal(browser.status, 403);
  for (const authorization of [undefined, '', 'Bearer', `Basic ${token}`, `Bearer ${token}x`, `Bearer ${token.slice(1)}`, `Bearer  ${token} extra`]) {
    const headers = { 'content-type': 'application/json' };
    if (authorization !== undefined) headers.authorization = authorization;
    const response = await handle(new Request('https://api.test/assess', { method: 'POST', headers, body: JSON.stringify(input) }));
    assert.equal(response.status, 401, String(authorization));
    assert.equal(await errorCode(response), 'access_denied');
    assert.equal(response.headers.get('www-authenticate'), 'Bearer');
  }
  assert.equal((await handle(post(input, { 'content-type': 'text/plain' }))).status, 415);
  assert.equal((await handle(post(input, { 'content-type': 'application/jsonx' }))).status, 415);
  assert.equal((await handle(post(input, { 'content-type': 'Application/JSON; charset=utf-8' }))).status, 200);
  assert.equal(quota.state.reserves, 1);
  assert.equal(calls.length, 1);
});

test('invalid requests never consume caller quota (review finding 1)', async () => {
  const { handle, quota, calls } = setup({ quota: fakeQuota({ dailyLimit: 2 }) });
  for (let index = 0; index < 20; index += 1) {
    const response = await handle(post({}));
    assert.equal(response.status, 400);
    assert.equal(await errorCode(response), 'invalid_input');
  }
  for (const body of ['{bad', '', 'null', '[]', JSON.stringify({ ...input, model: 'paid' })]) assert.equal((await handle(post(body))).status, 400);
  const invalidUtf8 = new Request('https://api.test/assess', { method: 'POST', headers: { 'content-type': 'application/json', authorization: `Bearer ${token}` }, body: new Uint8Array([0x7b, 0xff, 0x7d]) });
  assert.equal(await errorCode(await handle(invalidUtf8)), 'invalid_json');
  assert.equal(quota.state.reserves, 0);
  assert.equal(calls.length, 0);
  assert.equal((await handle(post(input))).status, 200);
  assert.equal((await handle(post(input))).status, 200);
  const exhausted = await handle(post(input));
  assert.equal(exhausted.status, 429);
  assert.equal(await errorCode(exhausted), 'local_quota_exhausted');
  assert.equal(exhausted.headers.get('retry-after'), '3600');
});

test('body size is bounded by declared length and by streamed bytes', async () => {
  const { handle, quota } = setup();
  const declared = await handle(post(JSON.stringify(input), { 'content-length': String(httpLimits.maxBodyBytes + 1) }));
  assert.equal(declared.status, 413);
  assert.equal(await errorCode(declared), 'input_too_large');
  const chunk = new TextEncoder().encode('x'.repeat(16384));
  let sent = 0;
  const stream = new ReadableStream({ pull(controller) { if (sent > httpLimits.maxBodyBytes * 4) return controller.close(); sent += chunk.byteLength; controller.enqueue(chunk); } });
  const streamed = await handle(new Request('https://api.test/assess', { method: 'POST', headers: { 'content-type': 'application/json', authorization: `Bearer ${token}` }, body: stream, duplex: 'half' }));
  assert.equal(streamed.status, 413);
  assert.ok(sent <= httpLimits.maxBodyBytes + 2 * chunk.byteLength, 'stops reading soon after the limit');
  assert.equal(quota.state.reserves, 0);
});

test('a stalled upload times out, is cancelled, and never holds a quota slot (review finding 2)', async () => {
  let cancelled = false;
  const { handle, quota } = setup({ limits: { ...httpLimits, bodyTimeoutMs: 150 } });
  const stalled = new ReadableStream({ start(controller) { controller.enqueue(new TextEncoder().encode('{"goal":')); }, cancel() { cancelled = true; } });
  const started = Date.now();
  const response = await handle(new Request('https://api.test/assess', { method: 'POST', headers: { 'content-type': 'application/json', authorization: `Bearer ${token}` }, body: stalled, duplex: 'half' }));
  assert.equal(response.status, 408);
  assert.equal(await errorCode(response), 'request_timeout');
  assert.ok(Date.now() - started < 2000);
  assert.equal(cancelled, true);
  assert.equal(quota.state.reserves, 0);
  assert.equal(quota.state.active, 0);
});

test('quota is refunded when no inference was attempted and kept when it was', async () => {
  const quota = fakeQuota({ dailyLimit: 5 });
  const before = setup({ quota, assess: async () => { throw new AssessmentError('catalog_unavailable', 503); } });
  assert.equal((await before.handle(post(input))).status, 503);
  assert.deepEqual(quota.state.releases.at(-1), { ticket: 't1', refund: true });
  assert.equal(quota.state.used, 0);
  const after = setup({ quota, assess: async (value, options) => { options.onInference(); throw new AssessmentError('invalid_evidence'); } });
  const response = await after.handle(post(input));
  assert.equal(response.status, 502);
  assert.equal(await errorCode(response), 'invalid_evidence');
  assert.deepEqual(quota.state.releases.at(-1), { ticket: 't2', refund: false });
  assert.equal(quota.state.used, 1);
  assert.equal(quota.state.active, 0);
});

test('the billed cost reaches the quota release on success and on a billed failure, never on a refund', async () => {
  const quota = fakeQuota({ dailyLimit: 10 });
  const ok = setup({ quota, assess: async (value, options) => { options.onInference(); return { ...result, actualCost: 0.00008 }; } });
  assert.equal((await ok.handle(post(input))).status, 200);
  assert.equal(quota.state.costs.at(-1), 0.00008);
  assert.equal(ok.logs.at(-1).cost, 0.00008);
  const billed = setup({ quota, assess: async (value, options) => { options.onInference(); throw Object.assign(new AssessmentError('invalid_evidence'), { cost: 0.0019 }); } });
  const failed = await billed.handle(post(input));
  assert.equal(failed.status, 502);
  assert.deepEqual(await failed.json(), { error: { code: 'invalid_evidence' } }, 'the cost is never sent to the client');
  assert.equal(quota.state.costs.at(-1), 0.0019);
  assert.deepEqual(quota.state.releases.at(-1), { ticket: 't2', refund: false });
  const refunded = setup({ quota, assess: async () => { throw new AssessmentError('model_unavailable', 503); } });
  await refunded.handle(post(input));
  assert.equal(quota.state.costs.at(-1), 0);
  assert.deepEqual(quota.state.releases.at(-1), { ticket: 't3', refund: true });
  for (const actualCost of [null, -1, Number.NaN, '0.1']) {
    const odd = setup({ quota, assess: async (value, options) => { options.onInference(); return { ...result, actualCost }; } });
    await odd.handle(post(input));
    assert.equal(quota.state.costs.at(-1), 0, String(actualCost));
  }
});

test('provider saturation, provider quota and caller quota stay distinguishable and carry Retry-After', async () => {
  for (const [error, status, code, retryAfter] of [
    [Object.assign(new AssessmentError('provider_busy', 503), { retryAfter: 7 }), 503, 'provider_busy', '7'],
    [Object.assign(new AssessmentError('quota_exhausted', 429), { retryAfter: 800 }), 429, 'quota_exhausted', '800'],
    [new AssessmentError('model_unavailable', 503), 503, 'model_unavailable', null],
    [new Error('raw upstream secret sk-or-123'), 500, 'internal_error', null],
  ]) {
    const { handle, logs } = setup({ assess: async (value, options) => { options.onInference(); throw error; } });
    const response = await handle(post(input));
    assert.equal(response.status, status);
    const body = await response.json();
    assert.deepEqual(body, { error: { code } });
    assert.equal(response.headers.get('retry-after'), retryAfter);
    assert.equal(JSON.stringify(logs).includes('secret'), false);
  }
  const busyGate = setup({ quota: fakeQuota({ maxActive: 0 }) });
  const busy = await busyGate.handle(post(input));
  assert.equal(busy.status, 503);
  assert.equal(await errorCode(busy), 'provider_busy');
  const broken = setup({ quota: { reserve: async () => { throw new Error('do down'); }, release: async () => {} } });
  const unavailable = await broken.handle(post(input));
  assert.equal(unavailable.status, 503);
  assert.equal(await errorCode(unavailable), 'quota_unavailable');
});

test('responses are no-store JSON and logs never contain learner text, source text or credentials', async () => {
  const secretInput = { goal: 'GOAL-MARKER explain', source: 'SOURCE-MARKER a passage with enough characters to pass.', answer: 'ANSWER-MARKER' };
  const { handle, logs } = setup();
  const response = await handle(post(secretInput));
  assert.equal(response.status, 200);
  assert.equal(response.headers.get('content-type'), 'application/json; charset=utf-8');
  assert.equal(response.headers.get('cache-control'), 'no-store');
  assert.equal(response.headers.get('x-content-type-options'), 'nosniff');
  assert.deepEqual(await response.json(), result);
  await handle(post({ ...secretInput, extra: 'EXTRA-MARKER' }));
  const text = JSON.stringify(logs);
  for (const marker of ['GOAL-MARKER', 'SOURCE-MARKER', 'ANSWER-MARKER', 'EXTRA-MARKER', token]) assert.equal(text.includes(marker), false, marker);
});

test('the deadline handed to the assessor is bounded by the request timeout', async () => {
  let received;
  const { handle } = setup({ limits: { ...httpLimits, requestTimeoutMs: 1200 }, assess: async (value, options) => { received = options.signal; await new Promise((resolve, reject) => options.signal.addEventListener('abort', () => reject(new AssessmentError('provider_unavailable', 503)))); } });
  const started = Date.now();
  const response = await handle(post(input));
  assert.equal(response.status, 503);
  assert.ok(received.aborted);
  assert.ok(Date.now() - started < 5000);
});

test('bearer parsing and secret comparison', async () => {
  assert.equal(bearerToken(`bearer ${token}`), token);
  assert.equal(bearerToken(`Bearer ${token} `), token);
  assert.equal(bearerToken(`Bearer ${token} more`), null);
  assert.equal(bearerToken(null), null);
  assert.equal(await sameSecret(token, token), true);
  assert.equal(await sameSecret(token, `${token}a`), false);
  assert.equal(await sameSecret('', token), false);
});

async function signInSetup({ verify, quota = fakeQuota() } = {}) {
  const sessions = createSessions({ secret: 'q'.repeat(40) });
  const google = await googleSigner();
  const keys = createGoogleKeys({ fetcher: jwksServer([google.jwk]).fetcher });
  const auth = { verify: verify ?? ((idToken) => verifyGoogleIdToken(idToken, { keys, audience, authorizedParties: [android] })), sessions };
  const principals = [];
  const tracked = { ...quota, reserve: (principal) => { principals.push(principal); return quota.reserve(principal); } };
  const logs = [];
  const handler = createHandler({ assess: async (value, options) => { options.onInference(); return result; }, quota: tracked, gatewayToken: token, auth, log: (entry) => logs.push(entry) });
  const signIn = (body, headers = {}) => handler(new Request('https://api.test/auth/google', { method: 'POST', headers: { 'content-type': 'application/json', ...headers }, body: typeof body === 'string' ? body : JSON.stringify(body) }));
  return { handler, google, sessions, principals, logs, signIn };
}

test('Google sign-in exchanges a valid ID token for a session and refuses everything else', async () => {
  const { handler, google, sessions, logs, signIn } = await signInSetup();
  const health = await handler(new Request('https://api.test/health'));
  assert.equal((await health.json()).signIn, true);
  const idToken = await google.sign({ at: Math.floor(Date.now() / 1000) });
  const response = await signIn({ idToken });
  assert.equal(response.status, 200);
  assert.equal(response.headers.get('cache-control'), 'no-store');
  const body = await response.json();
  assert.deepEqual(Object.keys(body).sort(), ['expiresAt', 'sessionToken']);
  assert.ok(await sessions.verify(body.sessionToken));
  assert.equal(JSON.stringify(body).includes('learner@example.com'), false);

  const wrong = await signIn({ idToken: await google.sign({ at: Math.floor(Date.now() / 1000), claims: { aud: 'other.apps.googleusercontent.com' } }) });
  assert.equal(wrong.status, 401);
  assert.equal(await errorCode(wrong), 'invalid_id_token');
  for (const [body, status, code] of [
    [{}, 400, 'invalid_input'],
    [{ idToken: 1 }, 400, 'invalid_input'],
    [{ idToken, extra: true }, 400, 'invalid_input'],
    ['{bad', 400, 'invalid_json'],
    [JSON.stringify({ idToken: 'x'.repeat(9000) }), 413, 'input_too_large'],
  ]) {
    const refused = await signIn(body);
    assert.equal(refused.status, status, code);
    assert.equal(await errorCode(refused), code);
  }
  assert.equal((await signIn({ idToken }, { 'content-type': 'text/plain' })).status, 415);
  assert.equal((await signIn({ idToken }, { origin: 'https://evil.test' })).status, 403);
  assert.equal((await handler(new Request('https://api.test/auth/google'))).status, 405);
  const text = JSON.stringify(logs);
  for (const secret of [idToken, body.sessionToken, 'learner@example.com', '110169484474386276334']) assert.equal(text.includes(secret), false);
  assert.ok(logs.some((entry) => entry.event === 'auth' && entry.reason === 'audience'));
});

test('sign-in reports an outage as retryable and is unavailable when not configured', async () => {
  const { signIn } = await signInSetup({ verify: async () => { throw new AuthError('auth_unavailable', 503, 'jwks_fetch'); } });
  const outage = await signIn({ idToken: 'a.b.c' });
  assert.equal(outage.status, 503);
  assert.equal(await errorCode(outage), 'auth_unavailable');
  assert.equal(outage.headers.get('retry-after'), '30');
  const { handle } = setup();
  const off = await handle(new Request('https://api.test/auth/google', { method: 'POST', headers: { 'content-type': 'application/json' }, body: '{}' }));
  assert.equal(off.status, 503);
  assert.equal(await errorCode(off), 'service_not_configured');
});

test('a session token unlocks checks as its user, while the owner token keeps working', async () => {
  const { handler, sessions, principals } = await signInSetup();
  const { sessionToken } = await sessions.issue('110169484474386276334');
  const asUser = await handler(post(input, { authorization: `Bearer ${sessionToken}` }));
  assert.equal(asUser.status, 200);
  assert.deepEqual(principals.at(-1), { user: await sessions.userKey('110169484474386276334') });
  assert.equal((await handler(post(input))).status, 200);
  assert.deepEqual(principals.at(-1), { owner: true });
  const forged = await createSessions({ secret: 'r'.repeat(40) }).issue('110169484474386276334');
  for (const authorization of [`Bearer ${forged.sessionToken}`, `Bearer ${sessionToken}x`, `Bearer vuse1.${token}`]) {
    const refused = await handler(post(input, { authorization }));
    assert.equal(refused.status, 401, authorization.slice(0, 20));
  }
  const withoutSignIn = setup();
  assert.equal((await withoutSignIn.handle(post(input, { authorization: `Bearer ${sessionToken}` }))).status, 401);
  assert.equal(principals.length, 2);
});

test('an owner access code that happens to start with vuse1. keeps working', async () => {
  const ownerCode = `vuse1.${'o'.repeat(40)}`;
  const sessions = createSessions({ secret: 'q'.repeat(40) });
  for (const auth of [undefined, { verify: async () => ({ sub: 'x' }), sessions }]) {
    const handler = createHandler({ assess: async (value, options) => { options.onInference(); return result; }, quota: fakeQuota(), gatewayToken: ownerCode, auth });
    const response = await handler(post(input, { authorization: `Bearer ${ownerCode}` }));
    assert.equal(response.status, 200, auth ? 'sign-in on' : 'sign-in off');
  }
});

test('responses tell the app how many checks are left and whether a check was spent', async () => {
  const at = Date.UTC(2026, 10, 7, 21, 30);
  const counting = (left) => ({ ...fakeQuota({ dailyLimit: 5 }), async reserve() { return { ok: true, ticket: 't', remaining: left }; }, async release() {} });
  const make = (quota, assess) => createHandler({ assess, quota, gatewayToken: token, now: () => at, defer: () => {} });
  const ok = await make(counting(4), async (value, options) => { options.onInference(); return result; })(post(input));
  assert.equal(ok.status, 200);
  assert.equal(ok.headers.get('x-vuse-checks-left'), '4');
  assert.equal(ok.headers.get('x-vuse-checks-reset'), '2026-11-08T00:00:00.000Z');
  assert.equal(ok.headers.get('x-vuse-check-spent'), '1');
  assert.deepEqual(Object.keys(await ok.json()).sort(), Object.keys(result).sort());
  const spent = await make(counting(3), async (value, options) => { options.onInference(); throw new AssessmentError('invalid_evidence'); })(post(input));
  assert.equal(spent.status, 502);
  assert.equal(spent.headers.get('x-vuse-check-spent'), '1');
  assert.equal(spent.headers.get('x-vuse-checks-left'), '3');
  const refunded = await make(counting(3), async () => { throw new AssessmentError('catalog_unavailable', 503); })(post(input));
  assert.equal(refunded.headers.get('x-vuse-check-spent'), '0');
  assert.equal(refunded.headers.get('x-vuse-checks-left'), null);
  const unknown = await make(counting(undefined), async (value, options) => { options.onInference(); return result; })(post(input));
  assert.equal(unknown.headers.get('x-vuse-checks-left'), null);
  const { handle } = setup({ quota: fakeQuota({ dailyLimit: 0 }) });
  const exhausted = await handle(post(input));
  assert.equal(exhausted.status, 429);
  assert.equal(exhausted.headers.get('x-vuse-checks-left'), '0');
  assert.ok(exhausted.headers.get('x-vuse-checks-reset').endsWith('T00:00:00.000Z'));
  const busy = await setup({ quota: fakeQuota({ maxActive: 0 }) }).handle(post(input));
  assert.equal(busy.headers.get('x-vuse-checks-left'), null);
});

test('checks left reads 0 while the daily spend cap or the provider credit is exhausted', async () => {
  const at = Date.UTC(2026, 10, 7, 21, 30);
  let calls = 0;
  const capped = { async reserve() { return { ok: false, status: 429, code: 'quota_exhausted', retryAfter: 9000 }; }, async release() {} };
  const refused = await createHandler({ assess: async () => { calls += 1; return result; }, quota: capped, gatewayToken: token, now: () => at, defer: () => {} })(post(input));
  assert.equal(refused.status, 429);
  assert.deepEqual(await refused.json(), { error: { code: 'quota_exhausted' } });
  assert.equal(refused.headers.get('retry-after'), '9000');
  assert.equal(refused.headers.get('x-vuse-checks-left'), '0');
  assert.equal(refused.headers.get('x-vuse-checks-reset'), '2026-11-08T00:00:00.000Z');
  assert.equal(refused.headers.get('x-vuse-check-spent'), null);
  assert.equal(calls, 0, 'no inference once the cap is reached');
  const open = { async reserve() { return { ok: true, ticket: 't', remaining: 120 }; }, async release() {} };
  const credits = await createHandler({ assess: async (value, options) => { options.onInference(); throw new AssessmentError('quota_exhausted', 429); }, quota: open, gatewayToken: token, now: () => at, defer: () => {} })(post(input));
  assert.equal(credits.status, 429);
  assert.equal(credits.headers.get('x-vuse-checks-left'), '0');
  assert.equal(credits.headers.get('x-vuse-check-spent'), '1');
});

test('local mode can run without remote authentication', async () => {
  const { handle } = setup({ requireAuth: false, gatewayToken: undefined });
  const response = await handle(new Request('https://api.test/assess', { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(input) }));
  assert.equal(response.status, 200);
});
