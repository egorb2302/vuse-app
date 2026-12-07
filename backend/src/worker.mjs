import { DurableObject } from 'cloudflare:workers';
import { authFor, quotaClient, userDailyLimitDefault } from './gates.mjs';
import { appRelease, createHandler, httpLimits } from './http.mjs';
import { createAssessor } from './provider.mjs';
import { QuotaLedger, quotaPolicy } from './quota.mjs';

export class QuotaGate extends DurableObject {
  constructor(ctx, env) {
    super(ctx, env);
    this.ledger = new QuotaLedger(ctx.storage.sql);
  }

  reserve(rawPolicy) {
    const policy = quotaPolicy(rawPolicy ?? {});
    if (!policy) throw new Error('invalid_quota_policy');
    return this.ledger.reserve(Date.now(), policy);
  }

  release(ticket, refund, cost) {
    return this.ledger.release(ticket, refund, cost, Date.now());
  }
}

let cachedAssessor = { key: null, assess: null };

function assessorFor(apiKey) {
  if (cachedAssessor.key !== apiKey) cachedAssessor = { key: apiKey, assess: createAssessor({ apiKey }) };
  return cachedAssessor.assess;
}

export default {
  async fetch(request, env, ctx) {
    const leaseMs = httpLimits.requestTimeoutMs + 10000;
    const policy = quotaPolicy({ dailyLimit: env.VUSE_DAILY_LIMIT, maxActive: env.VUSE_MAX_ACTIVE, dailySpendLimitUsd: env.VUSE_DAILY_SPEND_LIMIT_USD, leaseMs });
    const userPolicy = quotaPolicy({ dailyLimit: env.VUSE_USER_DAILY_LIMIT || userDailyLimitDefault, maxActive: '1', leaseMs });
    const ready = Boolean(policy && env.QUOTA && typeof env.OPENROUTER_API_KEY === 'string' && env.OPENROUTER_API_KEY.length > 0);
    const log = (entry) => console.log(JSON.stringify(entry));
    const handle = createHandler({
      assess: ready ? assessorFor(env.OPENROUTER_API_KEY) : undefined,
      quota: ready ? quotaClient(env.QUOTA, policy, userPolicy, { log }) : undefined,
      gatewayToken: env.VUSE_GATEWAY_TOKEN,
      auth: ready && userPolicy ? authFor(env) : undefined,
      app: appRelease(env.VUSE_APP_LATEST_VERSION, env.VUSE_APP_DOWNLOAD_URL),
      requireAuth: true,
      log,
      defer: (promise) => ctx.waitUntil(promise),
    });
    const pending = handle(request);
    ctx.waitUntil(pending.catch(() => {}));
    return pending;
  },
};
