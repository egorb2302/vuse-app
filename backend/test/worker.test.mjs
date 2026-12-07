import test from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { Miniflare, Response as MiniflareResponse, convertV4MiniflareOptions } from 'miniflare';
import { android, audience, googleSigner } from './google-fixtures.mjs';

const backend = join(dirname(fileURLToPath(import.meta.url)), '..');
const work = mkdtempSync(join(tmpdir(), 'vuse-worker-test-'));
const bundleDir = join(work, 'bundle');
const token = 'w'.repeat(40);
const providerKey = 'test-provider-key-value';
const model = 'google/gemma-4-26b-a4b-it';
const capped = { prompt: '0.00000008', completion: '0.00000030', request: '0', image: '0' };
const input = { goal: 'Explain nil', source: 'A nil error means no error was returned by the function.', answer: 'nil means no error' };

function wranglerEnv() {
  const env = { ...process.env, WRANGLER_SEND_METRICS: 'false' };
  delete env.CLOUDFLARE_API_TOKEN;
  delete env.CLOUDFLARE_ACCOUNT_ID;
  return env;
}

test.before(() => {
  const build = spawnSync(process.execPath, [join(backend, 'node_modules/wrangler/bin/wrangler.js'), 'deploy', '--dry-run', '--outdir', bundleDir], { cwd: backend, env: wranglerEnv(), encoding: 'utf8' });
  assert.equal(build.status, 0, build.stderr || build.stdout);
});

test.after(() => rmSync(work, { recursive: true, force: true }));

function fakeProvider() {
  const state = { calls: [], completions: 0, pricing: capped, mode: 'ok', gate: null, cost: 0.00008, bodies: [] };
  const handler = async (request) => {
    const url = new URL(request.url);
    const headers = Object.fromEntries(request.headers);
    state.calls.push({ url: request.url, authorization: headers.authorization ?? null });
    if (url.hostname !== 'openrouter.ai') return new MiniflareResponse('blocked', { status: 599 });
    if (url.pathname === `/api/v1/models/${model}/endpoints`) {
      return MiniflareResponse.json({ data: { id: model, endpoints: [{ provider_name: 'Fake', pricing: state.pricing, supported_parameters: ['response_format', 'structured_outputs'] }] } });
    }
    if (url.pathname === '/api/v1/chat/completions' && request.method === 'POST') {
      state.completions += 1;
      const body = await request.json();
      state.bodies.push(body);
      if (state.gate) await state.gate;
      if (state.mode === 'daily') return MiniflareResponse.json({ error: { code: 429, message: 'Rate limit exceeded: free-models-per-day', metadata: { headers: { 'X-RateLimit-Reset': String(Date.now() + 3600000) } } } }, { status: 429 });
      if (state.mode === 'busy') return MiniflareResponse.json({ error: { code: 429, message: 'Provider returned error', metadata: { raw: 'temporarily rate-limited upstream', provider_name: 'Fake' } } }, { status: 429, headers: { 'retry-after': '9' } });
      if (state.mode === 'credits') return MiniflareResponse.json({ error: { code: 402, message: 'Insufficient credits. Add more using https://openrouter.ai/credits' } }, { status: 402 });
      const data = JSON.parse(body.messages[1].content);
      const content = JSON.stringify({ summary: 'Checked against the source.', findings: [{ kind: 'correct', answerQuote: data.answer, explanation: 'The source states this.', evidenceId: data.sourceUnits[0].id }], followUp: { question: 'What happens when it is not nil?', purpose: 'Checks the other branch.' } });
      return MiniflareResponse.json({ choices: [{ finish_reason: 'stop', message: { content } }], usage: { prompt_tokens: 700, completion_tokens: 120, cost: state.cost } });
    }
    return new MiniflareResponse('not found', { status: 404 });
  };
  return { state, handler };
}

function apiWorker({ name = 'vuse-api-core', bindings = {}, quotaScript, provider }) {
  return {
    name,
    modules: true,
    scriptPath: join(bundleDir, 'worker.js'),
    modulesRoot: bundleDir,
    compatibilityDate: '2026-11-01',
    bindings: { OPENROUTER_API_KEY: providerKey, VUSE_GATEWAY_TOKEN: token, VUSE_DAILY_LIMIT: '3', VUSE_MAX_ACTIVE: '2', ...bindings },
    durableObjects: { QUOTA: quotaScript ? { className: 'QuotaGate', scriptName: quotaScript, useSQLite: true } : { className: 'QuotaGate', useSQLite: true } },
    outboundService: provider.handler,
  };
}

function start(persist, workers) {
  return new Miniflare(convertV4MiniflareOptions({ resourcePersistencePath: persist, workers }));
}

const assess = (mf, body = input, headers = {}, path = 'http://localhost/assess', workerName) => {
  const init = { method: 'POST', headers: { 'content-type': 'application/json', authorization: `Bearer ${token}`, ...headers }, body: typeof body === 'string' ? body : JSON.stringify(body) };
  return workerName ? mf.getWorker(workerName).then((worker) => worker.fetch(path, init)) : mf.dispatchFetch(path, init);
};

async function codeOf(response) {
  const text = await response.text();
  assert.equal(text.includes(providerKey), false, 'provider key never leaves the worker');
  return JSON.parse(text).error?.code ?? 'ok';
}

test('fails closed without secrets, a valid policy or the quota binding', async () => {
  const provider = fakeProvider();
  for (const variant of [{ OPENROUTER_API_KEY: '' }, { VUSE_GATEWAY_TOKEN: 'too-short' }, { VUSE_DAILY_LIMIT: 'lots' }, { VUSE_MAX_ACTIVE: '9' }, { VUSE_DAILY_SPEND_LIMIT_USD: '9' }, { VUSE_DAILY_SPEND_LIMIT_USD: 'no-limit' }]) {
    const persist = mkdtempSync(join(work, 'cfg-'));
    const mf = start(persist, [apiWorker({ bindings: variant, provider })]);
    try {
      const health = await mf.dispatchFetch('http://localhost/health');
      assert.equal(health.status, 503, JSON.stringify(variant));
      await health.text();
      const response = await assess(mf);
      assert.equal(response.status, 503);
      assert.equal(await codeOf(response), 'service_not_configured');
    } finally {
      await mf.dispose();
    }
  }
  const noBinding = { ...apiWorker({ provider }) };
  delete noBinding.durableObjects;
  const mf = start(mkdtempSync(join(work, 'cfg-')), [noBinding]);
  try {
    assert.equal(await codeOf(await assess(mf)), 'service_not_configured');
  } finally {
    await mf.dispose();
  }
  assert.equal(provider.state.calls.length, 0);
});

test('requires the gateway token and keeps the provider key server-side', async () => {
  const provider = fakeProvider();
  const mf = start(mkdtempSync(join(work, 'auth-')), [apiWorker({ provider })]);
  try {
    const health = await mf.dispatchFetch('http://localhost/health');
    assert.equal(health.status, 200);
    assert.deepEqual(await health.json(), { status: 'ok', providerChecked: false, signIn: false });
    for (const authorization of ['', `Bearer ${token}x`, `Bearer ${providerKey}`, `Basic ${token}`]) {
      const response = await assess(mf, input, { authorization });
      assert.equal(response.status, 401);
      assert.equal(await codeOf(response), 'access_denied');
    }
    assert.equal(provider.state.calls.length, 0);
    const ok = await assess(mf);
    assert.equal(ok.status, 200);
    assert.equal(ok.headers.get('cache-control'), 'no-store');
    const body = await ok.json();
    assert.deepEqual(Object.keys(body), ['assessment', 'model', 'groundedIn', 'actualCost']);
    assert.equal(body.assessment.findings[0].evidenceQuote, input.source);
    assert.equal(body.model, model);
    assert.equal(body.actualCost, 0.00008);
    assert.deepEqual(provider.state.bodies[0].provider, { max_price: { prompt: 0.10, completion: 0.35, request: 0, image: 0 }, require_parameters: true, allow_fallbacks: true });
    const catalogCall = provider.state.calls.find((call) => call.url.endsWith('/endpoints'));
    const completionCall = provider.state.calls.find((call) => call.url.endsWith('/chat/completions'));
    assert.equal(catalogCall.authorization, null);
    assert.equal(completionCall.authorization, `Bearer ${providerKey}`);
  } finally {
    await mf.dispose();
  }
});

test('invalid requests are free; the daily gate persists across restarts and alternate workers', async () => {
  const provider = fakeProvider();
  const persist = mkdtempSync(join(work, 'persist-'));
  let mf = start(persist, [apiWorker({ provider })]);
  try {
    for (let index = 0; index < 5; index += 1) assert.equal(await codeOf(await assess(mf, {})), 'invalid_input');
    assert.equal(await codeOf(await assess(mf, '{oops')), 'invalid_json');
    assert.equal(provider.state.completions, 0);
    for (let index = 0; index < 2; index += 1) assert.equal((await assess(mf)).status, 200);
  } finally {
    await mf.dispose();
  }
  mf = start(persist, [apiWorker({ provider })]);
  try {
    assert.equal((await assess(mf)).status, 200, 'third request of the day after a restart');
    const exhausted = await assess(mf);
    assert.equal(exhausted.status, 429);
    assert.equal(await codeOf(exhausted), 'local_quota_exhausted');
    assert.ok(Number(exhausted.headers.get('retry-after')) > 0);
  } finally {
    await mf.dispose();
  }
  mf = start(persist, [apiWorker({ provider }), apiWorker({ name: 'vuse-api-alternate', quotaScript: 'vuse-api-core', provider })]);
  try {
    const alternate = await assess(mf, input, {}, 'http://localhost/assess', 'vuse-api-alternate');
    assert.equal(alternate.status, 429, 'a different worker shares the same durable gate');
    assert.equal(await codeOf(alternate), 'local_quota_exhausted');
  } finally {
    await mf.dispose();
  }
  assert.equal(provider.state.completions, 3);
});

test('concurrent requests: leases cap parallel inference and the daily limit is exact under a burst', async () => {
  const provider = fakeProvider();
  let open;
  provider.state.gate = new Promise((resolve) => { open = resolve; });
  const mf = start(mkdtempSync(join(work, 'burst-')), [apiWorker({ provider, bindings: { VUSE_DAILY_LIMIT: '10', VUSE_MAX_ACTIVE: '2' } })]);
  try {
    const pending = Array.from({ length: 5 }, () => assess(mf));
    const deadline = Date.now() + 10000;
    while (provider.state.completions < 2 && Date.now() < deadline) await new Promise((resolve) => setTimeout(resolve, 25));
    await new Promise((resolve) => setTimeout(resolve, 300));
    open();
    const codes = await Promise.all((await Promise.all(pending)).map(codeOf));
    assert.equal(codes.filter((code) => code === 'ok').length, 2);
    assert.equal(codes.filter((code) => code === 'provider_busy').length, 3);
    assert.equal(provider.state.completions, 2);
  } finally {
    await mf.dispose();
  }
  const fast = fakeProvider();
  const burst = start(mkdtempSync(join(work, 'burst-')), [apiWorker({ provider: fast, bindings: { VUSE_DAILY_LIMIT: '3', VUSE_MAX_ACTIVE: '4' } })]);
  try {
    const codes = await Promise.all((await Promise.all(Array.from({ length: 8 }, () => assess(burst)))).map(codeOf));
    assert.equal(codes.filter((code) => code === 'ok').length, 3);
    assert.equal(codes.filter((code) => code === 'local_quota_exhausted' || code === 'provider_busy').length, 5);
    assert.equal(fast.state.completions, 3);
  } finally {
    await burst.dispose();
  }
});

test('an aborted client request does not strand its lease in the local runtime', async () => {
  const provider = fakeProvider();
  let open;
  provider.state.gate = new Promise((resolve) => { open = resolve; });
  const mf = start(mkdtempSync(join(work, 'abort-')), [apiWorker({ provider, bindings: { VUSE_DAILY_LIMIT: '10', VUSE_MAX_ACTIVE: '1' } })]);
  try {
    const controller = new AbortController();
    const abandoned = mf.dispatchFetch('http://localhost/assess', { method: 'POST', signal: controller.signal, headers: { 'content-type': 'application/json', authorization: `Bearer ${token}` }, body: JSON.stringify(input) }).then((response) => response.text(), (error) => error);
    const deadline = Date.now() + 10000;
    while (provider.state.completions < 1 && Date.now() < deadline) await new Promise((resolve) => setTimeout(resolve, 25));
    controller.abort();
    await abandoned;
    await new Promise((resolve) => setTimeout(resolve, 300));
    provider.state.gate = null;
    open();
    let code = 'provider_busy';
    for (let attempt = 0; attempt < 20 && code === 'provider_busy'; attempt += 1) {
      await new Promise((resolve) => setTimeout(resolve, 250));
      code = await codeOf(await assess(mf));
    }
    assert.equal(code, 'ok', 'the slot is released within seconds, not after the 60 s lease expiry');
  } finally {
    await mf.dispose();
  }
});

test('provider quota, credits, saturation and over-cap pricing stay distinct; pre-inference failures refund the gate', async () => {
  const provider = fakeProvider();
  const mf = start(mkdtempSync(join(work, 'errors-')), [apiWorker({ provider, bindings: { VUSE_DAILY_LIMIT: '3' } })]);
  try {
    provider.state.pricing = { prompt: '0.000002', completion: '0.000003' };
    for (let index = 0; index < 3; index += 1) {
      const priced = await assess(mf);
      assert.equal(priced.status, 503);
      assert.equal(await codeOf(priced), 'model_unavailable');
    }
    assert.equal(provider.state.completions, 0, 'no inference on a route above the price caps');
    provider.state.pricing = capped;
    provider.state.mode = 'busy';
    const busy = await assess(mf);
    assert.equal(busy.status, 503);
    assert.equal(busy.headers.get('retry-after'), '9');
    assert.equal(await codeOf(busy), 'provider_busy');
    provider.state.mode = 'credits';
    const credits = await assess(mf);
    assert.equal(credits.status, 429);
    assert.equal(credits.headers.get('x-vuse-checks-left'), '0');
    assert.equal(await codeOf(credits), 'quota_exhausted');
    provider.state.mode = 'daily';
    const daily = await assess(mf);
    assert.equal(daily.status, 429);
    assert.equal(await codeOf(daily), 'quota_exhausted');
    provider.state.mode = 'ok';
    const local = await assess(mf);
    assert.equal(await codeOf(local), 'local_quota_exhausted', 'three real inference attempts used the three-request day; over-cap refusals were refunded');
  } finally {
    await mf.dispose();
  }
});

test('the daily spend cap lives in the durable gate: billed checks add up, the cap refuses with zero checks left and survives a restart', async () => {
  const provider = fakeProvider();
  provider.state.cost = 0.012;
  const persist = mkdtempSync(join(work, 'spend-'));
  const bindings = { VUSE_DAILY_LIMIT: '50', VUSE_DAILY_SPEND_LIMIT_USD: '0.01' };
  let mf = start(persist, [apiWorker({ provider, bindings })]);
  let refused;
  try {
    const first = await assess(mf);
    assert.equal(first.status, 200);
    assert.equal((await first.json()).actualCost, 0.012);
    for (let attempt = 0; attempt < 20 && !refused; attempt += 1) {
      await new Promise((resolve) => setTimeout(resolve, 100));
      const response = await assess(mf);
      if (response.status === 429) refused = response;
      else await response.text();
    }
    assert.ok(refused, 'the cap closes the day once the billed cost is recorded');
    assert.equal(await codeOf(refused), 'quota_exhausted');
    assert.equal(refused.headers.get('x-vuse-checks-left'), '0');
    assert.ok(Number(refused.headers.get('retry-after')) > 0);
    assert.ok(provider.state.completions <= 2, 'at most the checks already in flight overshoot the cap');
  } finally {
    await mf.dispose();
  }
  const spent = provider.state.completions;
  mf = start(persist, [apiWorker({ provider, bindings })]);
  try {
    const again = await assess(mf);
    assert.equal(again.status, 429);
    assert.equal(await codeOf(again), 'quota_exhausted');
    assert.equal(provider.state.completions, spent, 'no inference after a restart either');
  } finally {
    await mf.dispose();
  }
  provider.state.cost = 0.004;
  provider.state.mode = 'credits';
  const failing = start(mkdtempSync(join(work, 'spend-')), [apiWorker({ provider, bindings: { VUSE_DAILY_LIMIT: '50', VUSE_DAILY_SPEND_LIMIT_USD: '0.01' } })]);
  try {
    for (let index = 0; index < 4; index += 1) assert.equal(await codeOf(await assess(failing)), 'quota_exhausted');
    provider.state.mode = 'ok';
    assert.equal((await assess(failing)).status, 200, 'unbilled 402 refusals add no spend');
  } finally {
    await failing.dispose();
  }
});

test('Google sign-in issues a session that checks within a personal daily limit; the owner token keeps the shared gate', async () => {
  const provider = fakeProvider();
  const google = await googleSigner();
  let googleCalls = 0;
  const outbound = async (request) => {
    const url = new URL(request.url);
    if (url.hostname === 'www.googleapis.com') {
      googleCalls += 1;
      if (url.pathname !== '/oauth2/v3/certs') return new MiniflareResponse('not found', { status: 404 });
      return MiniflareResponse.json({ keys: [google.jwk] }, { headers: { 'cache-control': 'public, max-age=3600' } });
    }
    return provider.handler(request);
  };
  const bindings = { GOOGLE_WEB_CLIENT_ID: audience, GOOGLE_ANDROID_CLIENT_IDS: android, VUSE_SESSION_SECRET: 'x'.repeat(40), VUSE_USER_DAILY_LIMIT: '1', VUSE_DAILY_LIMIT: '3' };
  const mf = start(mkdtempSync(join(work, 'signin-')), [{ ...apiWorker({ provider, bindings }), outboundService: outbound }]);
  try {
    const health = await mf.dispatchFetch('http://localhost/health');
    assert.deepEqual(await health.json(), { status: 'ok', providerChecked: false, signIn: true });
    const now = Math.floor(Date.now() / 1000);
    const signIn = async (claims) => mf.dispatchFetch('http://localhost/auth/google', { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ idToken: await google.sign({ at: now, claims }) }) });
    const first = await signIn({ sub: '111111111111111111111' });
    assert.equal(first.status, 200);
    const { sessionToken, expiresAt } = await first.json();
    assert.ok(Date.parse(expiresAt) > Date.now() + 29 * 86400000);
    const user = { authorization: `Bearer ${sessionToken}` };
    assert.equal((await assess(mf, input, user)).status, 200);
    const limited = await assess(mf, input, user);
    assert.equal(limited.status, 429);
    assert.equal(await codeOf(limited), 'local_quota_exhausted');
    assert.equal((await assess(mf)).status, 200, 'the owner token still uses the shared gate');
    const second = await (await signIn({ sub: '222222222222222222222' })).json();
    assert.equal((await assess(mf, input, { authorization: `Bearer ${second.sessionToken}` })).status, 200);
    const sharedExhausted = await assess(mf);
    assert.equal(sharedExhausted.status, 429, 'all principals share the daily budget');
    const wrongAudience = await signIn({ aud: 'someone-else.apps.googleusercontent.com' });
    assert.equal(wrongAudience.status, 401);
    assert.equal(await codeOf(wrongAudience), 'invalid_id_token');
    assert.equal(googleCalls, 1, 'Google keys are fetched once and cached');
    assert.equal(provider.state.completions, 3);
  } finally {
    await mf.dispose();
  }
});

test('one signed-in user gets one check at a time while another user still passes', async () => {
  const provider = fakeProvider();
  const google = await googleSigner();
  const outbound = async (request) => {
    const url = new URL(request.url);
    if (url.hostname === 'www.googleapis.com') return MiniflareResponse.json({ keys: [google.jwk] }, { headers: { 'cache-control': 'public, max-age=3600' } });
    return provider.handler(request);
  };
  const bindings = { GOOGLE_WEB_CLIENT_ID: audience, GOOGLE_ANDROID_CLIENT_IDS: android, VUSE_SESSION_SECRET: 'x'.repeat(40), VUSE_USER_DAILY_LIMIT: '5', VUSE_DAILY_LIMIT: '10', VUSE_MAX_ACTIVE: '2' };
  const mf = start(mkdtempSync(join(work, 'signin-busy-')), [{ ...apiWorker({ provider, bindings }), outboundService: outbound }]);
  try {
    const now = Math.floor(Date.now() / 1000);
    const session = async (sub) => (await (await mf.dispatchFetch('http://localhost/auth/google', { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ idToken: await google.sign({ at: now, claims: { sub } }) }) })).json()).sessionToken;
    const first = { authorization: `Bearer ${await session('333333333333333333333')}` };
    const second = { authorization: `Bearer ${await session('444444444444444444444')}` };
    let open;
    provider.state.gate = new Promise((resolve) => { open = resolve; });
    const held = assess(mf, input, first);
    let deadline = Date.now() + 15000;
    while (provider.state.completions < 1 && Date.now() < deadline) await new Promise((resolve) => setTimeout(resolve, 20));
    assert.equal(provider.state.completions, 1, 'the first check reached the provider');
    const busy = await assess(mf, input, first);
    assert.equal(busy.status, 503);
    assert.equal(await codeOf(busy), 'provider_busy');
    const other = assess(mf, input, second);
    deadline = Date.now() + 15000;
    while (provider.state.completions < 2 && Date.now() < deadline) await new Promise((resolve) => setTimeout(resolve, 20));
    assert.equal(provider.state.completions, 2, 'another user is not blocked');
    open();
    provider.state.gate = null;
    assert.equal((await held).status, 200);
    assert.equal((await other).status, 200);
    assert.equal((await assess(mf, input, first)).status, 200, 'the slot is free again after the first check');
  } finally {
    await mf.dispose();
  }
});

test('the Pages proxy forwards to the private worker and fails closed without its binding', async () => {
  const provider = fakeProvider();
  const proxy = { name: 'vuse-api-pages', modules: true, scriptPath: join(backend, 'cloudflare/pages/public/_worker.js'), modulesRoot: join(backend, 'cloudflare/pages/public'), compatibilityDate: '2026-11-01', serviceBindings: { API: 'vuse-api-core' } };
  const mf = start(mkdtempSync(join(work, 'pages-')), [proxy, apiWorker({ provider })]);
  try {
    assert.equal((await mf.dispatchFetch('http://localhost/health')).status, 200);
    const ok = await assess(mf);
    assert.equal(ok.status, 200);
    await ok.json();
    assert.equal((await assess(mf, input, { authorization: '' })).status, 401);
  } finally {
    await mf.dispose();
  }
  const unbound = { ...proxy };
  delete unbound.serviceBindings;
  const lonely = start(mkdtempSync(join(work, 'pages-')), [unbound]);
  try {
    const response = await lonely.dispatchFetch('http://localhost/assess', { method: 'POST' });
    assert.equal(response.status, 503);
    assert.equal(await codeOf(response), 'service_not_configured');
  } finally {
    await lonely.dispose();
  }
});
