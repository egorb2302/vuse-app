import test from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { request as httpRequest } from 'node:http';
import { connect } from 'node:net';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { httpLimits } from '../src/http.mjs';
import { localQuota, startLocalServer } from '../src/local-server.mjs';

const input = { goal: 'Explain nil', source: 'A nil error means no error was returned by the function.', answer: 'nil' };
const result = { assessment: { summary: 'ok', findings: [{ kind: 'unverified', answerQuote: 'nil', explanation: 'Too short to check.', evidenceQuote: '' }], followUp: { question: 'What does nil mean here?', purpose: 'Checks meaning.' } }, model: 'google/gemma-4-26b-a4b-it', groundedIn: 'provided_source', actualCost: 0.00008 };
const backend = join(dirname(fileURLToPath(import.meta.url)), '..');

async function withServer(options, run) {
  const quota = localQuota({ dailyLimit: options.dailyLimit ?? 20, maxActive: options.maxActive ?? 1, dailySpendLimitUsd: options.dailySpendLimitUsd });
  let assessed = 0;
  const server = await startLocalServer({ port: 0, quota, assess: async (value, { onInference }) => { assessed += 1; onInference(); return options.result ?? result; }, limits: { ...httpLimits, ...options.limits }, serverLimits: options.serverLimits });
  const base = `http://127.0.0.1:${server.address().port}`;
  try {
    await run({ base, quota, assessed: () => assessed, port: server.address().port });
  } finally {
    server.closeAllConnections();
    await new Promise((resolve) => server.close(resolve));
  }
}

const post = (base, body, headers = {}) => fetch(`${base}/assess`, { method: 'POST', headers: { 'content-type': 'application/json', ...headers }, body: typeof body === 'string' ? body : JSON.stringify(body) });

test('review finding 1: twenty invalid {} requests do not exhaust the local day', async () => {
  await withServer({ dailyLimit: 20 }, async ({ base, quota, assessed }) => {
    for (let index = 0; index < 20; index += 1) {
      const response = await post(base, {});
      assert.equal(response.status, 400);
      assert.deepEqual(await response.json(), { error: { code: 'invalid_input' } });
    }
    assert.equal(quota.snapshot().used, 0);
    assert.equal(assessed(), 0);
    const ok = await post(base, input);
    assert.equal(ok.status, 200);
    assert.deepEqual(await ok.json(), result);
    assert.equal(quota.snapshot().used, 1);
  });
});

test('review finding 2: a stalled upload is cut off and does not block other callers', async () => {
  await withServer({ maxActive: 1, limits: { bodyTimeoutMs: 400 } }, async ({ base, port, quota }) => {
    const socket = connect(port, '127.0.0.1');
    const closed = new Promise((resolve) => socket.on('close', resolve));
    let received = '';
    socket.on('data', (chunk) => { received += chunk.toString(); });
    socket.on('error', () => {});
    await new Promise((resolve) => socket.once('connect', resolve));
    socket.write('POST /assess HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Type: application/json\r\nContent-Length: 5000\r\n\r\n{"goal":"');
    const started = Date.now();
    const parallel = await post(base, input);
    assert.equal(parallel.status, 200, 'another caller is served while the upload stalls');
    assert.ok(Date.now() - started < 1500);
    await closed;
    assert.ok(Date.now() - started < 5000, 'the stalled connection is closed by the body deadline');
    assert.match(received, /^HTTP\/1\.1 408 /);
    assert.match(received, /"request_timeout"/);
    assert.equal(quota.snapshot().active, 0);
    assert.equal(quota.snapshot().used, 1);
  });
});

test('oversized declared and chunked bodies get a 413 response without reserving quota', async () => {
  await withServer({}, async ({ base, port, quota }) => {
    const big = await post(base, JSON.stringify({ ...input, source: 'x'.repeat(200000) }));
    assert.equal(big.status, 413);
    assert.deepEqual(await big.json(), { error: { code: 'input_too_large' } });
    const chunked = await new Promise((resolve, reject) => {
      const request = httpRequest({ host: '127.0.0.1', port, path: '/assess', method: 'POST', headers: { 'content-type': 'application/json', 'transfer-encoding': 'chunked' } }, (response) => {
        let body = '';
        response.on('data', (chunk) => { body += chunk; });
        response.on('end', () => resolve({ status: response.statusCode, body }));
      });
      request.on('error', reject);
      const piece = 'x'.repeat(16384);
      for (let index = 0; index < 13; index += 1) request.write(piece);
      request.end();
    });
    assert.equal(chunked.status, 413);
    assert.deepEqual(JSON.parse(chunked.body), { error: { code: 'input_too_large' } });
    assert.equal(quota.snapshot().used, 0);
    assert.equal(quota.snapshot().active, 0);
  });
});

test('the loopback server keeps the API boundary: origin refused, unknown routes 404, health is cheap', async () => {
  await withServer({}, async ({ base, assessed }) => {
    const health = await fetch(`${base}/health`);
    assert.equal(health.status, 200);
    assert.equal((await health.json()).status, 'ok');
    assert.equal((await fetch(`${base}/nope`)).status, 404);
    assert.equal((await post(base, input, { origin: 'http://evil.test' })).status, 403);
    assert.equal((await post(base, input, { 'content-type': 'text/plain' })).status, 415);
    assert.equal(assessed(), 0);
  });
});

test('the local server shares the gate code: the daily spend cap stops checks and reports zero left', async () => {
  await withServer({ dailyLimit: 20, dailySpendLimitUsd: '0.01', result: { ...result, actualCost: 0.006 } }, async ({ base, quota, assessed }) => {
    assert.equal((await post(base, input)).status, 200);
    assert.equal((await post(base, input)).status, 200);
    assert.equal(quota.snapshot().spentUsd, 0.012);
    const capped = await post(base, input);
    assert.equal(capped.status, 429);
    assert.deepEqual(await capped.json(), { error: { code: 'quota_exhausted' } });
    assert.equal(capped.headers.get('x-vuse-checks-left'), '0');
    assert.ok(Number(capped.headers.get('retry-after')) > 0);
    assert.equal(assessed(), 2);
  });
  assert.throws(() => localQuota({ dailySpendLimitUsd: '6' }), /invalid_quota_policy/);
  assert.throws(() => localQuota({ dailySpendLimitUsd: 'free' }), /invalid_quota_policy/);
});

test('the dev server reads OPENROUTER_PAID_API_KEY from VUSE_PERSONAL_ENV and never the old shared key', () => {
  const dir = mkdtempSync(join(tmpdir(), 'vuse-local-key-'));
  try {
    const personal = join(dir, 'personal.env');
    const shared = join(dir, 'shared.env');
    writeFileSync(personal, 'OPENROUTER_API_KEY=old-name-value\n');
    writeFileSync(shared, 'OPENROUTER_API_KEY=shared-value\nOPENROUTER_PAID_API_KEY=wrong-file-value\n');
    const env = { ...process.env, VUSE_PERSONAL_ENV: personal, VUSE_EXTERNAL_ENV: shared, VUSE_API_PORT: '48999' };
    delete env.OPENROUTER_PAID_API_KEY;
    delete env.OPENROUTER_API_KEY;
    const run = spawnSync(process.execPath, ['--disable-warning=ExperimentalWarning', 'src/local-server.mjs'], { cwd: backend, env, encoding: 'utf8', timeout: 20000 });
    assert.notEqual(run.status, 0);
    assert.match(run.stderr, /required_key_missing/);
    assert.doesNotMatch(run.stderr + run.stdout, /old-name-value|shared-value|wrong-file-value/);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});
