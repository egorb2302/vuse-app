import test from 'node:test';
import assert from 'node:assert/strict';
import { AuthError, authLimits, base64Url, clientIdList, createGoogleKeys, createSessions, isGoogleClientId, looksLikeSession, verifyGoogleIdToken } from '../src/auth.mjs';
import { android, audience, fixedNowMs as nowMs, googleSigner, jwksServer, part } from './google-fixtures.mjs';

const encoder = new TextEncoder();
const nowSeconds = Math.floor(nowMs / 1000);

async function rejection(promise) {
  try {
    await promise;
  } catch (error) {
    return error;
  }
  assert.fail('expected a rejection');
}

test('a valid Google ID token yields only its subject', async () => {
  const google = await googleSigner();
  const server = jwksServer([google.jwk]);
  const keys = createGoogleKeys({ fetcher: server.fetcher, now: () => nowMs });
  const result = await verifyGoogleIdToken(await google.sign(), { keys, audience, authorizedParties: [android], now: () => nowMs });
  assert.deepEqual(result, { sub: '110169484474386276334' });
  assert.deepEqual(server.state.urls, [authLimits.jwksUrl]);
  const bare = await verifyGoogleIdToken(await google.sign({ claims: { iss: 'accounts.google.com', azp: undefined } }), { keys, audience, now: () => nowMs });
  assert.equal(bare.sub, '110169484474386276334');
});

test('every wrong claim is rejected with one generic code and an internal reason', async () => {
  const google = await googleSigner();
  const keys = createGoogleKeys({ fetcher: jwksServer([google.jwk]).fetcher, now: () => nowMs });
  const cases = [
    [{ aud: 'other-client.apps.googleusercontent.com' }, 'audience'],
    [{ aud: [audience] }, 'audience'],
    [{ iss: 'https://evil.example.com' }, 'issuer'],
    [{ exp: nowSeconds - authLimits.clockSkewSeconds - 1 }, 'expired'],
    [{ exp: undefined }, 'expired'],
    [{ iat: nowSeconds + authLimits.clockSkewSeconds + 5 }, 'issued_in_future'],
    [{ nbf: nowSeconds + 3600 }, 'not_yet_valid'],
    [{ sub: undefined }, 'subject'],
    [{ sub: 'has spaces' }, 'subject'],
    [{ sub: 42 }, 'subject'],
    [{ azp: 'someone-else.apps.googleusercontent.com' }, 'authorized_party'],
    [{ azp: undefined }, 'authorized_party'],
  ];
  for (const [claims, reason] of cases) {
    const error = await rejection(verifyGoogleIdToken(await google.sign({ claims }), { keys, audience, authorizedParties: [android], now: () => nowMs }));
    assert.ok(error instanceof AuthError, reason);
    assert.equal(error.code, 'invalid_id_token', reason);
    assert.equal(error.status, 401, reason);
    assert.equal(error.reason, reason);
  }
  const slightlyLate = await verifyGoogleIdToken(await google.sign({ claims: { exp: nowSeconds - 30 } }), { keys, audience, now: () => nowMs });
  assert.equal(slightlyLate.sub, '110169484474386276334');
});

test('signature, algorithm and shape attacks fail before any claim is trusted', async () => {
  const google = await googleSigner();
  const impostor = await googleSigner();
  const keys = createGoogleKeys({ fetcher: jwksServer([google.jwk]).fetcher, now: () => nowMs });
  const options = { keys, audience, now: () => nowMs };
  const valid = await google.sign();
  const [head, body, signature] = valid.split('.');
  const otherBody = part({ iss: 'https://accounts.google.com', aud: audience, sub: 'attacker', iat: nowSeconds, exp: nowSeconds + 3600 });
  const cases = [
    [`${part({ alg: 'none', kid: 'k1' })}.${body}.`, 'shape'],
    [`${part({ alg: 'none', kid: 'k1' })}.${body}.${signature}`, 'header'],
    [`${part({ alg: 'HS256', kid: 'k1' })}.${body}.${signature}`, 'header'],
    [`${part({ alg: 'RS256' })}.${body}.${signature}`, 'header'],
    [`${part({ alg: 'RS256', kid: 'k1', crit: ['exp'] })}.${body}.${signature}`, 'header'],
    [`${head}.${otherBody}.${signature}`, 'signature'],
    [await impostor.sign(), 'signature'],
    [await google.sign({ header: { kid: 'unknown' } }), 'unknown_key'],
    [`${head}.${body}`, 'shape'],
    [`${head}.${body}.${signature}.extra`, 'shape'],
    [`${head}.${body}.${signature.slice(0, -1)}!`, 'encoding'],
    [`${head}.${base64Url(encoder.encode('[1,2]'))}.${signature}`, 'encoding'],
    [`${head}.${base64Url(encoder.encode('not json'))}.${signature}`, 'encoding'],
    ['x'.repeat(authLimits.maxIdTokenLength + 1), 'size'],
    ['', 'size'],
    [null, 'size'],
  ];
  for (const [token, reason] of cases) {
    const error = await rejection(verifyGoogleIdToken(token, options));
    assert.equal(error.code, 'invalid_id_token', reason);
    assert.equal(error.reason, reason, String(token).slice(0, 40));
  }
});

test('keys follow Cache-Control, an unknown key id refetches at most every 30 s, and outages report auth_unavailable', async () => {
  const first = await googleSigner('k1');
  const second = await googleSigner('k2');
  let time = nowMs;
  const server = jwksServer((call) => (call === 1 ? [first.jwk] : [first.jwk, second.jwk]), { cacheControl: 'public, max-age=600' });
  const keys = createGoogleKeys({ fetcher: server.fetcher, now: () => time });
  const options = { keys, audience, now: () => time };
  await verifyGoogleIdToken(await first.sign(), options);
  await verifyGoogleIdToken(await first.sign(), options);
  assert.equal(server.state.calls, 1);
  time += 10000;
  assert.equal((await rejection(verifyGoogleIdToken(await second.sign({ at: Math.floor(time / 1000) }), options))).reason, 'unknown_key');
  assert.equal(server.state.calls, 1);
  time += authLimits.jwksRetryMs;
  assert.equal((await verifyGoogleIdToken(await second.sign({ at: Math.floor(time / 1000) }), options)).sub, '110169484474386276334');
  assert.equal(server.state.calls, 2);
  time += 601000;
  await verifyGoogleIdToken(await first.sign({ at: Math.floor(time / 1000) }), options);
  assert.equal(server.state.calls, 3);

  const concurrent = jwksServer([first.jwk]);
  const shared = createGoogleKeys({ fetcher: concurrent.fetcher, now: () => nowMs });
  await Promise.all(Array.from({ length: 5 }, async () => verifyGoogleIdToken(await first.sign(), { keys: shared, audience, now: () => nowMs })));
  assert.equal(concurrent.state.calls, 1);

  for (const [server, reason] of [
    [jwksServer([first.jwk], { offline: true }), 'jwks_fetch'],
    [jwksServer([first.jwk], { status: 500 }), 'jwks_status'],
    [jwksServer([], {}), 'jwks_empty'],
    [jwksServer([{ ...first.jwk, kty: 'EC' }, { ...first.jwk, alg: 'RS512' }, { ...first.jwk, use: 'enc' }]), 'jwks_empty'],
  ]) {
    const broken = createGoogleKeys({ fetcher: server.fetcher, now: () => nowMs });
    const error = await rejection(verifyGoogleIdToken(await first.sign(), { keys: broken, audience, now: () => nowMs }));
    assert.equal(error.code, 'auth_unavailable', reason);
    assert.equal(error.status, 503, reason);
    assert.equal(error.reason, reason);
  }
});

test('a failed key refresh is not retried for 30 s, and expired keys are kept while Google is down', async () => {
  const google = await googleSigner();
  let time = nowMs;
  let down = true;
  const server = jwksServer([google.jwk], { cacheControl: 'public, max-age=60' });
  const fetcher = async (...args) => {
    if (down) {
      server.state.calls += 1;
      throw new TypeError('network down');
    }
    return server.fetcher(...args);
  };
  const keys = createGoogleKeys({ fetcher, now: () => time });
  const options = { keys, audience, now: () => time };
  assert.equal((await rejection(verifyGoogleIdToken(await google.sign(), options))).reason, 'jwks_fetch');
  for (let index = 0; index < 5; index += 1) {
    assert.equal((await rejection(verifyGoogleIdToken(await google.sign(), options))).reason, 'jwks_cooldown');
  }
  assert.equal(server.state.calls, 1, 'no refetch storm while Google is unreachable');
  time += authLimits.jwksRetryMs;
  down = false;
  assert.ok(await verifyGoogleIdToken(await google.sign({ at: Math.floor(time / 1000) }), options));
  assert.equal(server.state.calls, 2);
  time += 61000;
  down = true;
  assert.ok(await verifyGoogleIdToken(await google.sign({ at: Math.floor(time / 1000) }), options), 'stale keys still verify');
  assert.ok(await verifyGoogleIdToken(await google.sign({ at: Math.floor(time / 1000) }), options));
  assert.equal(server.state.calls, 3);
  const unknown = await rejection(verifyGoogleIdToken(await google.sign({ at: Math.floor(time / 1000), header: { kid: 'new' } }), options));
  assert.equal(unknown.code, 'auth_unavailable', 'an unknown key during an outage is retryable, not a rejection');
  assert.equal(unknown.reason, 'jwks_cooldown');
  assert.equal(server.state.calls, 3);
  time += authLimits.jwksMaxAgeMs;
  const tooOld = await rejection(verifyGoogleIdToken(await google.sign({ at: Math.floor(time / 1000) }), options));
  assert.equal(tooOld.code, 'auth_unavailable', 'stale keys are dropped a day after they expired');
  assert.equal(server.state.calls, 4);
});

test('a Google answer without usable keys drops the cached keys', async () => {
  const google = await googleSigner();
  let time = nowMs;
  const server = jwksServer((call) => (call === 1 ? [google.jwk] : [{ ...google.jwk, kty: 'EC' }]), { cacheControl: 'public, max-age=60' });
  const keys = createGoogleKeys({ fetcher: server.fetcher, now: () => time });
  const options = { keys, audience, now: () => time };
  assert.ok(await verifyGoogleIdToken(await google.sign(), options));
  time += 61000;
  const emptied = await rejection(verifyGoogleIdToken(await google.sign({ at: Math.floor(time / 1000) }), options));
  assert.equal(emptied.reason, 'jwks_empty');
  const after = await rejection(verifyGoogleIdToken(await google.sign({ at: Math.floor(time / 1000) }), options));
  assert.equal(after.reason, 'jwks_cooldown');
  assert.equal(server.state.calls, 2);
});

test('session tokens round-trip, expire, hide the Google subject and resist tampering', async () => {
  let time = nowMs;
  const secret = 's'.repeat(43);
  const sessions = createSessions({ secret, now: () => time });
  const issued = await sessions.issue('110169484474386276334');
  assert.match(issued.sessionToken, /^vuse1\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]{43}$/);
  assert.equal(issued.expiresAt, new Date(nowMs + 30 * 86400000).toISOString().replace(/\.\d{3}Z$/, '.000Z'));
  assert.equal(issued.sessionToken.includes('110169484474386276334'), false);
  assert.equal(Buffer.from(issued.sessionToken.split('.')[1], 'base64url').toString().includes('110169484474386276334'), false);
  assert.ok(looksLikeSession(issued.sessionToken));
  assert.equal(looksLikeSession('g'.repeat(43)), false);
  const verified = await sessions.verify(issued.sessionToken);
  assert.match(verified.user, /^[A-Za-z0-9_-]{24}$/);
  assert.equal(verified.user, await sessions.userKey('110169484474386276334'));
  assert.notEqual(verified.user, await sessions.userKey('110169484474386276335'));

  const [prefix, payload, signature] = issued.sessionToken.split('.');
  const forged = base64Url(encoder.encode(JSON.stringify({ ...JSON.parse(Buffer.from(payload, 'base64url').toString()), u: 'A'.repeat(24) })));
  for (const token of [`${prefix}.${forged}.${signature}`, `${prefix}.${payload}.${'A'.repeat(43)}`, `vuse2.${payload}.${signature}`, `${prefix}.${payload}`, '', 'x'.repeat(600), null]) {
    assert.equal(await sessions.verify(token), null, String(token).slice(0, 30));
  }
  assert.equal(await createSessions({ secret: 't'.repeat(43), now: () => time }).verify(issued.sessionToken), null);
  time += 30 * 86400000 - 1000;
  assert.ok(await sessions.verify(issued.sessionToken));
  time += 1000;
  assert.equal(await sessions.verify(issued.sessionToken), null);
  assert.throws(() => createSessions({ secret: 'short' }), /session_secret_too_short/);
});

test('client id configuration accepts only Google OAuth client ids', () => {
  assert.equal(isGoogleClientId(audience), true);
  for (const value of ['', 'abc', `${audience}.evil.com`, ' ' + audience, undefined, 42]) assert.equal(isGoogleClientId(value), false, String(value));
  assert.deepEqual(clientIdList(undefined), []);
  assert.deepEqual(clientIdList(' '), []);
  assert.deepEqual(clientIdList(`${android}, ${audience}`), [android, audience]);
  assert.equal(clientIdList(`${android},not-a-client`), null);
  assert.equal(clientIdList(', ,'), null);
  assert.equal(clientIdList(`${android},`), null);
});
