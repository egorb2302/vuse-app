import { base64Url } from '../src/auth.mjs';

export const audience = '123456789012-abcdefghijklmnopqrstuvwxyz012345.apps.googleusercontent.com';
export const android = '123456789012-zyxwvutsrqponmlkjihgfedcba543210.apps.googleusercontent.com';
export const subject = '110169484474386276334';
export const fixedNowMs = Date.UTC(2026, 10, 5, 12, 0, 0);

const encoder = new TextEncoder();

export const part = (value) => base64Url(encoder.encode(JSON.stringify(value)));

export async function googleSigner(kid = 'k1') {
  const pair = await crypto.subtle.generateKey({ name: 'RSASSA-PKCS1-v1_5', modulusLength: 2048, publicExponent: new Uint8Array([1, 0, 1]), hash: 'SHA-256' }, true, ['sign', 'verify']);
  const jwk = { ...(await crypto.subtle.exportKey('jwk', pair.publicKey)), kid, alg: 'RS256', use: 'sig' };
  async function sign({ header = {}, claims = {}, at = Math.floor(fixedNowMs / 1000) } = {}) {
    const head = part({ alg: 'RS256', kid, typ: 'JWT', ...header });
    const body = part({ iss: 'https://accounts.google.com', aud: audience, azp: android, sub: subject, email: 'learner@example.com', email_verified: true, name: 'Test Learner', iat: at - 10, exp: at + 3600, ...claims });
    const signature = new Uint8Array(await crypto.subtle.sign('RSASSA-PKCS1-v1_5', pair.privateKey, encoder.encode(`${head}.${body}`)));
    return `${head}.${body}.${base64Url(signature)}`;
  }
  return { jwk, sign };
}

export function jwksServer(keysFor, { cacheControl = 'public, max-age=3600, must-revalidate', status = 200, offline = false } = {}) {
  const state = { calls: 0, urls: [] };
  const fetcher = async (url) => {
    state.calls += 1;
    state.urls.push(String(url));
    if (offline) throw new TypeError('network down');
    const keys = typeof keysFor === 'function' ? keysFor(state.calls) : keysFor;
    return new Response(JSON.stringify({ keys }), { status, headers: { 'cache-control': cacheControl, 'content-type': 'application/json' } });
  };
  return { fetcher, state };
}
