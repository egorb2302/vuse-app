import { authLimits, clientIdList, createGoogleKeys, createSessions, isGoogleClientId, verifyGoogleIdToken } from './auth.mjs';

export const sharedQuotaName = 'personal-alpha';
export const userDailyLimitDefault = '10';

const googleKeys = createGoogleKeys();

export const releaseAttempts = 3;
export const releaseBackoffMs = 50;

export function quotaClient(namespace, policy, userPolicy, { log = () => {}, wait = (ms) => new Promise((resolve) => setTimeout(resolve, ms)) } = {}) {
  const gate = (name) => namespace.get(namespace.idFromName(name));
  const shared = () => gate(sharedQuotaName);

  async function releaseWithRetry(name, ticket, refund, cost) {
    if (typeof ticket !== 'string') return false;
    for (let attempt = 1; attempt <= releaseAttempts; attempt += 1) {
      try {
        return await gate(name).release(ticket, refund, cost);
      } catch (error) {
        if (attempt === releaseAttempts || error?.overloaded === true) {
          log({ event: 'quota_release', status: 503, code: 'release_failed', gate: name === sharedQuotaName ? 'shared' : 'user' });
          return false;
        }
        await wait(releaseBackoffMs * 2 ** (attempt - 1));
      }
    }
    return false;
  }

  return {
    async reserve(principal) {
      if (!principal?.user) {
        const reservation = await shared().reserve({ ...policy });
        return reservation?.ok ? { ...reservation, ticket: { shared: reservation.ticket } } : reservation;
      }
      if (!userPolicy) return { ok: false, status: 503, code: 'quota_unavailable', retryAfter: 30 };
      const name = `user:${principal.user}`;
      const personal = await gate(name).reserve({ ...userPolicy });
      if (!personal?.ok) return personal;
      let reservation;
      try {
        reservation = await shared().reserve({ ...policy });
      } catch (error) {
        await releaseWithRetry(name, personal.ticket, true);
        throw error;
      }
      if (!reservation?.ok) {
        await releaseWithRetry(name, personal.ticket, true);
        return reservation;
      }
      const left = [reservation.remaining, personal.remaining].filter(Number.isInteger);
      return { ...reservation, remaining: left.length ? Math.min(...left) : undefined, ticket: { shared: reservation.ticket, user: principal.user, personal: personal.ticket } };
    },
    async release(ticket, refund, cost) {
      await Promise.allSettled([
        releaseWithRetry(sharedQuotaName, ticket?.shared, refund, cost),
        ticket?.user ? releaseWithRetry(`user:${ticket.user}`, ticket.personal, refund) : null,
      ]);
    },
  };
}

let cachedSessions = { secret: null, sessions: null };

function sessionsFor(secret) {
  if (cachedSessions.secret !== secret) cachedSessions = { secret, sessions: createSessions({ secret }) };
  return cachedSessions.sessions;
}

export function authFor(env, keys = googleKeys) {
  const audience = env.GOOGLE_WEB_CLIENT_ID;
  const authorizedParties = clientIdList(env.GOOGLE_ANDROID_CLIENT_IDS);
  const secret = env.VUSE_SESSION_SECRET;
  if (!isGoogleClientId(audience) || authorizedParties === null || typeof secret !== 'string' || secret.length < authLimits.minSessionSecretLength) return undefined;
  return {
    verify: (idToken) => verifyGoogleIdToken(idToken, { keys, audience, authorizedParties }),
    sessions: sessionsFor(secret),
  };
}
