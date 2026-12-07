import { AssessmentError, validateInput } from './assessment.mjs';
import { AuthError, looksLikeSession } from './auth.mjs';

export const httpLimits = Object.freeze({
  maxBodyBytes: 98304,
  maxAuthBodyBytes: 8192,
  bodyTimeoutMs: 10000,
  requestTimeoutMs: 50000,
  minGatewayTokenLength: 32,
});

const baseHeaders = Object.freeze({
  'content-type': 'application/json; charset=utf-8',
  'cache-control': 'no-store',
  'x-content-type-options': 'nosniff',
  'referrer-policy': 'no-referrer',
});

function json(status, body, extra) {
  return new Response(JSON.stringify(body), { status, headers: { ...baseHeaders, ...extra } });
}

function nextUtcDay(ms) {
  const day = new Date(ms);
  return new Date(Date.UTC(day.getUTCFullYear(), day.getUTCMonth(), day.getUTCDate() + 1)).toISOString();
}

function checksLeft(left, ms) {
  return Number.isInteger(left) && left >= 0 ? { 'x-vuse-checks-left': String(left), 'x-vuse-checks-reset': nextUtcDay(ms) } : {};
}

function exhausted(code) {
  return code === 'local_quota_exhausted' || code === 'quota_exhausted';
}

function billed(cost) {
  return typeof cost === 'number' && Number.isFinite(cost) && cost > 0 ? cost : 0;
}

function failure(status, code, retryAfter, extra) {
  return json(status, { error: { code } }, { ...(retryAfter ? { 'retry-after': String(retryAfter) } : {}), ...extra });
}

async function digest(value) {
  return new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(value)));
}

export async function sameSecret(supplied, expected) {
  const [left, right] = await Promise.all([digest(supplied), digest(expected)]);
  let difference = 0;
  for (let index = 0; index < left.length; index += 1) difference |= left[index] ^ right[index];
  return difference === 0;
}

export function bearerToken(header) {
  const match = /^Bearer[ \t]+([\x21-\x7e]+)[ \t]*$/i.exec(header ?? '');
  return match ? match[1] : null;
}

function isJson(contentType) {
  const media = (contentType ?? '').split(';')[0].trim().toLowerCase();
  return media === 'application/json';
}

export async function readBody(request, { maxBodyBytes, bodyTimeoutMs }) {
  const declared = request.headers.get('content-length');
  if (declared !== null && Number(declared) > maxBodyBytes) throw new AssessmentError('input_too_large', 413);
  if (!request.body) return new Uint8Array(0);
  const reader = request.body.getReader();
  const chunks = [];
  let size = 0;
  let timer;
  const timeout = new Promise((_, reject) => {
    timer = setTimeout(() => reject(new AssessmentError('request_timeout', 408)), bodyTimeoutMs);
  });
  try {
    while (true) {
      const { done, value } = await Promise.race([reader.read(), timeout]);
      if (done) break;
      size += value.byteLength;
      if (size > maxBodyBytes) throw new AssessmentError('input_too_large', 413);
      chunks.push(value);
    }
  } catch (error) {
    reader.cancel().catch(() => {});
    throw error instanceof AssessmentError ? error : new AssessmentError('invalid_json', 400);
  } finally {
    clearTimeout(timer);
  }
  const joined = new Uint8Array(size);
  let offset = 0;
  for (const chunk of chunks) {
    joined.set(chunk, offset);
    offset += chunk.byteLength;
  }
  return joined;
}

function parseJson(bytes) {
  try {
    return JSON.parse(new TextDecoder('utf-8', { fatal: true }).decode(bytes));
  } catch {
    throw new AssessmentError('invalid_json', 400);
  }
}

async function signIn(request, auth, limits, log) {
  if (!isJson(request.headers.get('content-type'))) return failure(415, 'json_required');
  let idToken;
  try {
    const body = parseJson(await readBody(request, { maxBodyBytes: limits.maxAuthBodyBytes, bodyTimeoutMs: limits.bodyTimeoutMs }));
    if (!body || typeof body !== 'object' || Array.isArray(body) || Object.keys(body).length !== 1 || typeof body.idToken !== 'string') throw new AssessmentError('invalid_input', 400);
    idToken = body.idToken;
  } catch (error) {
    log({ event: 'auth', status: error.status ?? 400, code: error.code ?? 'invalid_input' });
    return failure(error.status ?? 400, error.code ?? 'invalid_input');
  }
  try {
    const { sub } = await auth.verify(idToken);
    const session = await auth.sessions.issue(sub);
    log({ event: 'auth', status: 200, code: 'ok' });
    return json(200, session);
  } catch (error) {
    const known = error instanceof AuthError;
    const status = known ? error.status : 500;
    const code = known ? error.code : 'internal_error';
    log({ event: 'auth', status, code, reason: known ? error.reason : 'internal' });
    return failure(status, code, status === 503 ? 30 : undefined);
  }
}

async function principalFor(request, { requireAuth, gatewayToken, auth }) {
  if (!requireAuth) return { owner: true };
  const supplied = bearerToken(request.headers.get('authorization'));
  if (!supplied) return null;
  if (await sameSecret(supplied, gatewayToken)) return { owner: true };
  if (!auth || !looksLikeSession(supplied)) return null;
  const session = await auth.sessions.verify(supplied);
  return session ? { user: session.user } : null;
}

export function appRelease(version, downloadUrl) {
  if (typeof version !== 'string' || !/^\d{1,4}\.\d{1,4}\.\d{1,4}$/.test(version) || typeof downloadUrl !== 'string') return null;
  if (downloadUrl.length > 512 || /[?#]/.test(downloadUrl)) return null;
  let url;
  try {
    url = new URL(downloadUrl);
  } catch {
    return null;
  }
  if (url.protocol !== 'https:' || url.hostname !== 'github.com' || url.port || url.username || url.password || url.search || url.hash) return null;
  if (!url.pathname.startsWith('/egorb2302/vuse-releases/') || url.href !== downloadUrl) return null;
  return Object.freeze({ latestVersion: version, downloadUrl });
}

export function createHandler({ assess, quota, gatewayToken, auth, app = null, requireAuth = true, limits = httpLimits, now = Date.now, log = () => {}, defer = (promise) => promise }) {
  const configured = typeof assess === 'function' && quota && typeof quota.reserve === 'function' && (!requireAuth || (typeof gatewayToken === 'string' && gatewayToken.length >= limits.minGatewayTokenLength));
  const signInReady = Boolean(configured && requireAuth && auth && typeof auth.verify === 'function' && auth.sessions);

  return async function handle(request) {
    const url = new URL(request.url);
    if (url.pathname === '/health') {
      if (request.method !== 'GET') return failure(405, 'method_not_allowed', undefined, { allow: 'GET' });
      return configured ? json(200, { status: 'ok', providerChecked: false, signIn: signInReady, ...(app ? { app } : {}) }) : json(503, { status: 'not_ready', error: { code: 'service_not_configured' } });
    }
    if (url.pathname === '/auth/google') {
      if (request.method !== 'POST') return failure(405, 'method_not_allowed', undefined, { allow: 'POST' });
      if (request.headers.has('origin')) return failure(403, 'origin_not_allowed');
      if (!signInReady) return failure(503, 'service_not_configured');
      return signIn(request, auth, limits, log);
    }
    if (url.pathname !== '/assess') return failure(404, 'not_found');
    if (request.method !== 'POST') return failure(405, 'method_not_allowed', undefined, { allow: 'POST' });
    if (request.headers.has('origin')) return failure(403, 'origin_not_allowed');
    if (!configured) return failure(503, 'service_not_configured');
    const principal = await principalFor(request, { requireAuth, gatewayToken, auth: signInReady ? auth : null });
    if (!principal) return failure(401, 'access_denied', undefined, { 'www-authenticate': 'Bearer' });
    if (!isJson(request.headers.get('content-type'))) return failure(415, 'json_required');

    const started = now();
    let input;
    try {
      input = validateInput(parseJson(await readBody(request, limits)));
    } catch (error) {
      log({ event: 'assess', status: error.status ?? 400, code: error.code ?? 'invalid_input' });
      return failure(error.status ?? 400, error.code ?? 'invalid_input');
    }

    let reservation;
    try {
      reservation = await quota.reserve(principal);
    } catch {
      log({ event: 'assess', status: 503, code: 'quota_unavailable' });
      return failure(503, 'quota_unavailable', 30);
    }
    if (!reservation?.ok) {
      const status = reservation?.status ?? 503;
      const code = reservation?.code ?? 'quota_unavailable';
      log({ event: 'assess', status, code });
      return failure(status, code, reservation?.retryAfter, exhausted(code) ? checksLeft(0, now()) : undefined);
    }

    let inferenceStarted = false;
    let cost = 0;
    try {
      const remaining = Math.max(1000, limits.requestTimeoutMs - (now() - started));
      const result = await assess(input, { signal: AbortSignal.timeout(remaining), onInference: () => { inferenceStarted = true; } });
      cost = billed(result?.actualCost);
      log({ event: 'assess', status: 200, code: 'ok', ms: now() - started, findings: result?.assessment?.findings?.length ?? 0, cost });
      return json(200, result, { ...checksLeft(reservation.remaining, now()), 'x-vuse-check-spent': '1' });
    } catch (error) {
      const known = error instanceof AssessmentError;
      const status = known ? error.status : 500;
      const code = known ? error.code : 'internal_error';
      cost = billed(error?.cost);
      log({ event: 'assess', status, code, ms: now() - started, inference: inferenceStarted, cost });
      const spent = inferenceStarted ? { ...checksLeft(exhausted(code) ? 0 : reservation.remaining, now()), 'x-vuse-check-spent': '1' } : { 'x-vuse-check-spent': '0' };
      return failure(status, code, known ? error.retryAfter : undefined, spent);
    } finally {
      defer(Promise.resolve().then(() => quota.release(reservation.ticket, !inferenceStarted, cost)).catch(() => {}));
    }
  };
}
