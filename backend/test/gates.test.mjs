import test from 'node:test';
import assert from 'node:assert/strict';
import { authFor, quotaClient, releaseAttempts, sharedQuotaName } from '../src/gates.mjs';
import { audience, android, googleSigner, jwksServer } from './google-fixtures.mjs';
import { createGoogleKeys } from '../src/auth.mjs';

function fakeNamespace({ limits = {}, failing = new Set(), releaseFailures = {}, releaseDelay = {}, overloaded = false } = {}) {
  const gates = new Map();
  const calls = [];
  const failuresLeft = { ...releaseFailures };
  const gate = (name) => {
    if (!gates.has(name)) gates.set(name, { used: 0, active: new Set(), next: 0 });
    const state = gates.get(name);
    return {
      async reserve(policy) {
        calls.push(['reserve', name, policy.dailyLimit, policy.maxActive]);
        if (failing.has(name)) throw new Error('object unavailable');
        const limit = limits[name] ?? policy.dailyLimit;
        if (state.active.size >= policy.maxActive) return { ok: false, status: 503, code: 'provider_busy', retryAfter: 5 };
        if (state.used >= limit) return { ok: false, status: 429, code: 'local_quota_exhausted', retryAfter: 3600 };
        state.used += 1;
        const ticket = `${name}#${(state.next += 1)}`;
        state.active.add(ticket);
        return { ok: true, ticket, remaining: limit - state.used };
      },
      async release(ticket, refund, cost) {
        calls.push(['release', name, ticket, refund, cost]);
        const kind = name === sharedQuotaName ? 'shared' : 'user';
        if (failuresLeft[kind] > 0) {
          failuresLeft[kind] -= 1;
          throw Object.assign(new Error('object reset'), overloaded ? { overloaded: true } : {});
        }
        if (releaseDelay[kind]) await new Promise((resolve) => setTimeout(resolve, releaseDelay[kind]));
        if (typeof ticket !== 'string' || !state.active.delete(ticket)) return false;
        if (refund === true) state.used -= 1;
        return true;
      },
    };
  };
  return {
    gates,
    calls,
    idFromName: (name) => name,
    get: (id) => gate(id),
  };
}

const policy = Object.freeze({ dailyLimit: 20, maxActive: 2, leaseMs: 60000 });
const userPolicy = Object.freeze({ dailyLimit: 2, maxActive: 1, leaseMs: 60000 });

test('the owner token uses only the shared gate', async () => {
  const namespace = fakeNamespace();
  const quota = quotaClient(namespace, policy, userPolicy);
  const reservation = await quota.reserve({ owner: true });
  assert.equal(reservation.ok, true);
  assert.deepEqual(reservation.ticket, { shared: `${sharedQuotaName}#1` });
  await quota.release(reservation.ticket, false);
  assert.deepEqual([...namespace.gates.keys()], [sharedQuotaName]);
  assert.equal(namespace.gates.get(sharedQuotaName).used, 1);
  const legacy = await quota.reserve();
  assert.equal(legacy.ok, true);
});

test('a signed-in user spends a personal slot and a shared slot and releases both the same way', async () => {
  const namespace = fakeNamespace();
  const quota = quotaClient(namespace, policy, userPolicy);
  const first = await quota.reserve({ user: 'U'.repeat(24) });
  assert.equal(first.ok, true);
  assert.equal(first.ticket.user, 'U'.repeat(24));
  await quota.release(first.ticket, true);
  assert.equal(namespace.gates.get(`user:${'U'.repeat(24)}`).used, 0);
  assert.equal(namespace.gates.get(sharedQuotaName).used, 0);
  for (let index = 0; index < 2; index += 1) {
    const reservation = await quota.reserve({ user: 'U'.repeat(24) });
    assert.equal(reservation.ok, true);
    await quota.release(reservation.ticket, false);
  }
  const exhausted = await quota.reserve({ user: 'U'.repeat(24) });
  assert.deepEqual(exhausted, { ok: false, status: 429, code: 'local_quota_exhausted', retryAfter: 3600 });
  assert.equal(namespace.gates.get(sharedQuotaName).used, 2);
  const other = await quota.reserve({ user: 'V'.repeat(24) });
  assert.equal(other.ok, true);
});

test('the billed cost goes to the shared gate only, for the owner and for signed-in users', async () => {
  const namespace = fakeNamespace();
  const quota = quotaClient(namespace, policy, userPolicy);
  const user = await quota.reserve({ user: 'U'.repeat(24) });
  await quota.release(user.ticket, false, 0.0004);
  const owner = await quota.reserve({ owner: true });
  await quota.release(owner.ticket, false, 0.0002);
  const releases = namespace.calls.filter(([kind]) => kind === 'release').map(([, name, , , cost]) => [name, cost]);
  assert.deepEqual(releases.sort(), [[sharedQuotaName, 0.0002], [sharedQuotaName, 0.0004], [`user:${'U'.repeat(24)}`, undefined]].sort());
});

test('checks left are the smaller of the personal and the shared remainder', async () => {
  const namespace = fakeNamespace({ limits: { [sharedQuotaName]: 3 } });
  const quota = quotaClient(namespace, policy, { ...userPolicy, dailyLimit: 10 });
  const personalFirst = await quota.reserve({ user: 'U'.repeat(24) });
  assert.equal(personalFirst.remaining, 2, 'shared pool of 3 binds before the personal 10');
  await quota.release(personalFirst.ticket, false);
  const wide = quotaClient(fakeNamespace(), policy, userPolicy);
  const narrow = await wide.reserve({ user: 'V'.repeat(24) });
  assert.equal(narrow.remaining, 1, 'personal 2 binds before the shared 20');
  const owner = await wide.reserve({ owner: true });
  assert.equal(owner.remaining, 18, 'the owner sees the shared remainder');
});

test('a refused or broken shared gate refunds the personal slot', async () => {
  const full = fakeNamespace({ limits: { [sharedQuotaName]: 0 } });
  const quota = quotaClient(full, policy, userPolicy);
  const refused = await quota.reserve({ user: 'U'.repeat(24) });
  assert.equal(refused.ok, false);
  assert.equal(refused.code, 'local_quota_exhausted');
  const mine = full.gates.get(`user:${'U'.repeat(24)}`);
  assert.equal(mine.used, 0);
  assert.equal(mine.active.size, 0);

  const broken = fakeNamespace({ failing: new Set([sharedQuotaName]) });
  const brokenQuota = quotaClient(broken, policy, userPolicy);
  await assert.rejects(brokenQuota.reserve({ user: 'U'.repeat(24) }), /object unavailable/);
  const refunded = broken.gates.get(`user:${'U'.repeat(24)}`);
  assert.equal(refunded.used, 0);
  assert.equal(refunded.active.size, 0);

  const noPolicy = quotaClient(fakeNamespace(), policy, null);
  assert.deepEqual(await noPolicy.reserve({ user: 'U'.repeat(24) }), { ok: false, status: 503, code: 'quota_unavailable', retryAfter: 30 });
});

test('a failing release is retried and never cuts the other gate short', async () => {
  const flaky = fakeNamespace({ releaseFailures: { user: 2 } });
  const quota = quotaClient(flaky, policy, userPolicy);
  const reservation = await quota.reserve({ user: 'U'.repeat(24) });
  await quota.release(reservation.ticket, true);
  assert.equal(flaky.gates.get(`user:${'U'.repeat(24)}`).used, 0);
  assert.equal(flaky.gates.get(sharedQuotaName).used, 0);

  const logs = [];
  const broken = fakeNamespace({ releaseFailures: { shared: releaseAttempts }, releaseDelay: { user: 30 } });
  const brokenQuota = quotaClient(broken, policy, userPolicy, { log: (entry) => logs.push(entry) });
  const held = await brokenQuota.reserve({ user: 'U'.repeat(24) });
  await brokenQuota.release(held.ticket, true);
  const mine = broken.gates.get(`user:${'U'.repeat(24)}`);
  assert.equal(mine.used, 0, 'the delayed personal release still completed');
  assert.equal(mine.active.size, 0);
  assert.deepEqual(logs, [{ event: 'quota_release', status: 503, code: 'release_failed', gate: 'shared' }]);

  const refundFlaky = fakeNamespace({ limits: { [sharedQuotaName]: 0 }, releaseFailures: { user: 1 } });
  const refundQuota = quotaClient(refundFlaky, policy, userPolicy);
  assert.equal((await refundQuota.reserve({ user: 'U'.repeat(24) })).ok, false);
  assert.equal(refundFlaky.gates.get(`user:${'U'.repeat(24)}`).used, 0, 'a refund survives one transient failure');

  const waits = [];
  const backoff = fakeNamespace({ releaseFailures: { user: 2 } });
  const backoffQuota = quotaClient(backoff, policy, userPolicy, { wait: async (ms) => { waits.push(ms); } });
  const slot = await backoffQuota.reserve({ user: 'U'.repeat(24) });
  await backoffQuota.release(slot.ticket, false);
  assert.deepEqual(waits, [50, 100], 'retries back off exponentially');

  const overloadedLogs = [];
  const busy = fakeNamespace({ releaseFailures: { user: 1 }, overloaded: true });
  const busyQuota = quotaClient(busy, policy, userPolicy, { log: (entry) => overloadedLogs.push(entry), wait: async () => { throw new Error('must not wait'); } });
  const busySlot = await busyQuota.reserve({ user: 'U'.repeat(24) });
  await busyQuota.release(busySlot.ticket, false);
  assert.equal(busy.calls.filter(([kind, name]) => kind === 'release' && name.startsWith('user:')).length, 1, 'an overloaded object is not retried');
  assert.deepEqual(overloadedLogs, [{ event: 'quota_release', status: 503, code: 'release_failed', gate: 'user' }]);
});

test('sign-in is configured only with valid client ids and a long session secret', async () => {
  const secret = 'z'.repeat(40);
  assert.equal(authFor({ VUSE_SESSION_SECRET: secret }), undefined);
  assert.equal(authFor({ GOOGLE_WEB_CLIENT_ID: 'abc', VUSE_SESSION_SECRET: secret }), undefined);
  assert.equal(authFor({ GOOGLE_WEB_CLIENT_ID: audience, VUSE_SESSION_SECRET: 'short' }), undefined);
  assert.equal(authFor({ GOOGLE_WEB_CLIENT_ID: audience, GOOGLE_ANDROID_CLIENT_IDS: 'bad', VUSE_SESSION_SECRET: secret }), undefined);
  assert.equal(authFor({ GOOGLE_WEB_CLIENT_ID: audience, GOOGLE_ANDROID_CLIENT_IDS: ', ,', VUSE_SESSION_SECRET: secret }), undefined);
  assert.equal(authFor({ GOOGLE_WEB_CLIENT_ID: audience, GOOGLE_ANDROID_CLIENT_IDS: `${android},`, VUSE_SESSION_SECRET: secret }), undefined);
  const google = await googleSigner();
  const keys = createGoogleKeys({ fetcher: jwksServer([google.jwk]).fetcher });
  const auth = authFor({ GOOGLE_WEB_CLIENT_ID: audience, GOOGLE_ANDROID_CLIENT_IDS: android, VUSE_SESSION_SECRET: secret }, keys);
  const now = Math.floor(Date.now() / 1000);
  assert.deepEqual(await auth.verify(await google.sign({ at: now })), { sub: '110169484474386276334' });
  await assert.rejects(auth.verify(await google.sign({ at: now, claims: { azp: audience } })), (error) => error.reason === 'authorized_party');
  const session = await auth.sessions.issue('110169484474386276334');
  assert.ok(await auth.sessions.verify(session.sessionToken));
});
