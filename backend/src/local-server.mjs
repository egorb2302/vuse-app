import { mkdirSync } from 'node:fs';
import { DatabaseSync } from 'node:sqlite';
import { fileURLToPath } from 'node:url';
import { readProviderKey } from './external-env.mjs';
import { createHandler, httpLimits } from './http.mjs';
import { createNodeServer } from './node-server.mjs';
import { createAssessor } from './provider.mjs';
import { QuotaLedger, quotaPolicy } from './quota.mjs';

export function sqliteAdapter(database) {
  return {
    exec(query, ...bindings) {
      const rows = database.prepare(query).all(...bindings);
      return { toArray: () => rows };
    },
  };
}

export function localQuota({ path = ':memory:', dailyLimit, maxActive, dailySpendLimitUsd, now = Date.now } = {}) {
  const policy = quotaPolicy({ dailyLimit, maxActive, dailySpendLimitUsd, leaseMs: httpLimits.requestTimeoutMs + 10000 });
  if (!policy) throw new Error('invalid_quota_policy');
  const ledger = new QuotaLedger(sqliteAdapter(new DatabaseSync(path)));
  return {
    reserve: async () => ledger.reserve(now(), policy),
    release: async (ticket, refund, cost) => ledger.release(ticket, refund, cost, now()),
    snapshot: () => ledger.snapshot(now()),
  };
}

export function startLocalServer({ port, host = '127.0.0.1', assess, quota, log = () => {}, limits = httpLimits, serverLimits }) {
  const server = createNodeServer(createHandler({ assess, quota, requireAuth: false, log, limits }), serverLimits);
  return new Promise((resolve, reject) => {
    server.once('error', reject);
    server.listen(port, host, () => resolve(server));
  });
}

if (import.meta.main) {
  const port = Number(process.env.VUSE_API_PORT ?? 48671);
  if (!Number.isInteger(port) || port < 1024 || port > 65535) throw new Error('invalid_port');
  const apiKey = readProviderKey();
  const stateDir = new URL('../../.local/', import.meta.url);
  mkdirSync(stateDir, { recursive: true });
  const quota = localQuota({ path: fileURLToPath(new URL('vuse-local-quota.sqlite', stateDir)), dailyLimit: process.env.VUSE_DAILY_LIMIT, maxActive: process.env.VUSE_MAX_ACTIVE, dailySpendLimitUsd: process.env.VUSE_DAILY_SPEND_LIMIT_USD });
  await startLocalServer({ port, assess: createAssessor({ apiKey }), quota, log: (entry) => console.log(JSON.stringify(entry)) });
  console.log(`vuse local API: http://127.0.0.1:${port}; paid route with price caps and a daily spend cap; loopback only; no authentication`);
}
