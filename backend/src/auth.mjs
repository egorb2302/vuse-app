const encoder = new TextEncoder();
const decoder = new TextDecoder('utf-8', { fatal: true });

export const authLimits = Object.freeze({
  maxIdTokenLength: 4096,
  maxSessionTokenLength: 512,
  minSessionSecretLength: 32,
  sessionDays: 30,
  clockSkewSeconds: 60,
  jwksUrl: 'https://www.googleapis.com/oauth2/v3/certs',
  jwksMinAgeMs: 60000,
  jwksMaxAgeMs: 86400000,
  jwksDefaultAgeMs: 3600000,
  jwksRetryMs: 30000,
  jwksTimeoutMs: 5000,
});

const googleIssuers = new Set(['accounts.google.com', 'https://accounts.google.com']);
const clientIdPattern = /^[0-9]+-[0-9a-z]+\.apps\.googleusercontent\.com$/;

export class AuthError extends Error {
  constructor(code, status = 401, reason = code) {
    super(code);
    this.code = code;
    this.status = status;
    this.reason = reason;
  }
}

function rejected(reason) {
  return new AuthError('invalid_id_token', 401, reason);
}

export function base64UrlBytes(text) {
  if (typeof text !== 'string' || !/^[A-Za-z0-9_-]*$/.test(text) || text.length % 4 === 1) throw rejected('encoding');
  const binary = atob(text.replace(/-/g, '+').replace(/_/g, '/') + '==='.slice((text.length + 3) % 4));
  return Uint8Array.from(binary, (character) => character.charCodeAt(0));
}

export function base64Url(bytes) {
  let binary = '';
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

function jsonPart(text) {
  let value;
  try {
    value = JSON.parse(decoder.decode(base64UrlBytes(text)));
  } catch {
    throw rejected('encoding');
  }
  if (!value || typeof value !== 'object' || Array.isArray(value)) throw rejected('encoding');
  return value;
}

export function isGoogleClientId(value) {
  return typeof value === 'string' && clientIdPattern.test(value);
}

export function clientIdList(value) {
  if (value === undefined || value === null || String(value).trim() === '') return [];
  const ids = String(value).split(',').map((item) => item.trim());
  return ids.every(isGoogleClientId) ? ids : null;
}

function maxAge(cacheControl) {
  const match = /(?:^|,)\s*max-age=(\d+)/i.exec(cacheControl ?? '');
  const ms = match ? Number(match[1]) * 1000 : authLimits.jwksDefaultAgeMs;
  return Math.min(authLimits.jwksMaxAgeMs, Math.max(authLimits.jwksMinAgeMs, ms));
}

export function createGoogleKeys({ fetcher = (...args) => fetch(...args), now = Date.now, url = authLimits.jwksUrl } = {}) {
  const empty = () => ({ keys: new Map(), expires: 0, staleUntil: 0 });
  let cache = empty();
  let attempted = -Infinity;
  let failed = false;
  let loading = null;

  async function download() {
    attempted = now();
    failed = true;
    let response;
    try {
      response = await fetcher(url, { headers: { accept: 'application/json' }, signal: AbortSignal.timeout(authLimits.jwksTimeoutMs) });
    } catch {
      throw new AuthError('auth_unavailable', 503, 'jwks_fetch');
    }
    if (!response.ok) throw new AuthError('auth_unavailable', 503, 'jwks_status');
    let body;
    try {
      body = await response.json();
    } catch {
      throw new AuthError('auth_unavailable', 503, 'jwks_body');
    }
    const keys = new Map();
    for (const jwk of Array.isArray(body?.keys) ? body.keys : []) {
      if (jwk?.kty !== 'RSA' || typeof jwk.kid !== 'string' || typeof jwk.n !== 'string' || typeof jwk.e !== 'string') continue;
      if ((jwk.alg !== undefined && jwk.alg !== 'RS256') || (jwk.use !== undefined && jwk.use !== 'sig')) continue;
      try {
        keys.set(jwk.kid, await crypto.subtle.importKey('jwk', { kty: 'RSA', n: jwk.n, e: jwk.e, alg: 'RS256', ext: true }, { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['verify']));
      } catch {}
    }
    if (keys.size === 0) {
      cache = empty();
      throw new AuthError('auth_unavailable', 503, 'jwks_empty');
    }
    const expires = now() + maxAge(response.headers.get('cache-control'));
    cache = { keys, expires, staleUntil: expires + authLimits.jwksMaxAgeMs };
    failed = false;
    return keys;
  }

  function refresh() {
    loading ??= download().finally(() => {
      loading = null;
    });
    return loading;
  }

  const mayFetch = () => loading !== null || now() - attempted >= authLimits.jwksRetryMs;
  const cooldown = () => new AuthError('auth_unavailable', 503, 'jwks_cooldown');

  return {
    async key(kid) {
      if (now() >= cache.staleUntil) cache = empty();
      if (now() >= cache.expires) {
        if (mayFetch()) {
          try {
            await refresh();
          } catch (error) {
            if (cache.keys.size === 0) throw error;
          }
        } else if (cache.keys.size === 0) {
          throw cooldown();
        }
      }
      if (!cache.keys.has(kid)) {
        if (mayFetch()) await refresh();
        else if (failed) throw cooldown();
      }
      return cache.keys.get(kid) ?? null;
    },
  };
}

export async function verifyGoogleIdToken(token, { keys, audience, authorizedParties = [], now = Date.now }) {
  if (typeof token !== 'string' || token.length === 0 || token.length > authLimits.maxIdTokenLength) throw rejected('size');
  const parts = token.split('.');
  if (parts.length !== 3 || parts.some((part) => part.length === 0)) throw rejected('shape');
  const header = jsonPart(parts[0]);
  if (header.alg !== 'RS256' || typeof header.kid !== 'string' || header.kid.length === 0 || header.kid.length > 128 || Object.hasOwn(header, 'crit')) throw rejected('header');
  const payload = jsonPart(parts[1]);
  const signature = base64UrlBytes(parts[2]);
  const key = await keys.key(header.kid);
  if (!key) throw rejected('unknown_key');
  const signed = await crypto.subtle.verify('RSASSA-PKCS1-v1_5', key, signature, encoder.encode(`${parts[0]}.${parts[1]}`));
  if (!signed) throw rejected('signature');
  const seconds = Math.floor(now() / 1000);
  const skew = authLimits.clockSkewSeconds;
  if (!googleIssuers.has(payload.iss)) throw rejected('issuer');
  if (payload.aud !== audience) throw rejected('audience');
  if (authorizedParties.length > 0 && !authorizedParties.includes(payload.azp)) throw rejected('authorized_party');
  if (!Number.isFinite(payload.exp) || payload.exp + skew <= seconds) throw rejected('expired');
  if (!Number.isFinite(payload.iat) || payload.iat - skew > seconds) throw rejected('issued_in_future');
  if (payload.nbf !== undefined && (!Number.isFinite(payload.nbf) || payload.nbf - skew > seconds)) throw rejected('not_yet_valid');
  if (typeof payload.sub !== 'string' || !/^[0-9A-Za-z_-]{1,255}$/.test(payload.sub)) throw rejected('subject');
  return { sub: payload.sub };
}

export function createSessions({ secret, now = Date.now, days = authLimits.sessionDays }) {
  if (typeof secret !== 'string' || secret.length < authLimits.minSessionSecretLength) throw new Error('session_secret_too_short');
  const key = crypto.subtle.importKey('raw', encoder.encode(secret), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign', 'verify']);

  async function sign(message) {
    return new Uint8Array(await crypto.subtle.sign('HMAC', await key, encoder.encode(message)));
  }

  return {
    async userKey(sub) {
      return base64Url((await sign(`vuse-user:${sub}`)).slice(0, 18));
    },
    async issue(sub) {
      const iat = Math.floor(now() / 1000);
      const exp = iat + days * 86400;
      const payload = base64Url(encoder.encode(JSON.stringify({ v: 1, u: await this.userKey(sub), iat, exp })));
      const signature = base64Url(await sign(`vuse1.${payload}`));
      return { sessionToken: `vuse1.${payload}.${signature}`, expiresAt: new Date(exp * 1000).toISOString() };
    },
    async verify(token) {
      if (typeof token !== 'string' || token.length > authLimits.maxSessionTokenLength) return null;
      const match = /^vuse1\.([A-Za-z0-9_-]+)\.([A-Za-z0-9_-]{43})$/.exec(token);
      if (!match) return null;
      let signature;
      let payload;
      try {
        signature = base64UrlBytes(match[2]);
        if (!(await crypto.subtle.verify('HMAC', await key, signature, encoder.encode(`vuse1.${match[1]}`)))) return null;
        payload = jsonPart(match[1]);
      } catch {
        return null;
      }
      const seconds = Math.floor(now() / 1000);
      if (payload.v !== 1 || typeof payload.u !== 'string' || !/^[A-Za-z0-9_-]{24}$/.test(payload.u)) return null;
      if (!Number.isInteger(payload.iat) || !Number.isInteger(payload.exp) || payload.exp <= seconds || payload.iat > seconds + authLimits.clockSkewSeconds) return null;
      return { user: payload.u };
    },
  };
}

export function looksLikeSession(token) {
  return typeof token === 'string' && token.startsWith('vuse1.');
}
