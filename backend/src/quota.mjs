const dayMs = 86400000;

export const quotaDefaults = Object.freeze({ dailyLimit: 300, maxActive: 2, dailySpendLimitUsd: 0.5 });
export const quotaCeilings = Object.freeze({ dailyLimit: 500, maxActive: 4, dailySpendLimitUsd: 5 });
export const quotaFloors = Object.freeze({ dailySpendLimitUsd: 0.01 });

export function utcDay(nowMs) {
  return new Date(nowMs).toISOString().slice(0, 10);
}

export function secondsUntilNextUtcDay(nowMs) {
  return Math.max(1, Math.ceil((Math.floor(nowMs / dayMs + 1) * dayMs - nowMs) / 1000));
}

function boundedInteger(raw, fallback, max) {
  if (raw === undefined || raw === null || raw === '') return fallback;
  const text = String(raw).trim();
  if (!/^\d+$/.test(text)) return null;
  const value = Number(text);
  return value >= 1 && value <= max ? value : null;
}

function boundedAmount(raw, fallback, min, max) {
  if (raw === undefined || raw === null || raw === '') return fallback;
  const text = String(raw).trim();
  if (!/^\d+(?:\.\d+)?$/.test(text)) return null;
  const value = Number(text);
  return value >= min && value <= max ? value : null;
}

export function quotaPolicy({ dailyLimit, maxActive, leaseMs, dailySpendLimitUsd }) {
  const policy = {
    dailyLimit: boundedInteger(dailyLimit, quotaDefaults.dailyLimit, quotaCeilings.dailyLimit),
    maxActive: boundedInteger(maxActive, quotaDefaults.maxActive, quotaCeilings.maxActive),
    dailySpendLimitUsd: boundedAmount(dailySpendLimitUsd, quotaDefaults.dailySpendLimitUsd, quotaFloors.dailySpendLimitUsd, quotaCeilings.dailySpendLimitUsd),
    leaseMs,
  };
  if (policy.dailyLimit === null || policy.maxActive === null || policy.dailySpendLimitUsd === null || !Number.isInteger(leaseMs) || leaseMs < 1000 || leaseMs > 300000) return null;
  return Object.freeze(policy);
}

export class QuotaLedger {
  constructor(sql) {
    this.sql = sql;
    sql.exec('CREATE TABLE IF NOT EXISTS usage (day TEXT PRIMARY KEY, used INTEGER NOT NULL)');
    sql.exec('CREATE TABLE IF NOT EXISTS lease (id TEXT PRIMARY KEY, day TEXT NOT NULL, expires INTEGER NOT NULL)');
    sql.exec('CREATE TABLE IF NOT EXISTS spend (day TEXT PRIMARY KEY, usd REAL NOT NULL)');
  }

  spent(day) {
    return this.sql.exec('SELECT usd FROM spend WHERE day = ?', day).toArray()[0]?.usd ?? 0;
  }

  reserve(nowMs, policy) {
    const day = utcDay(nowMs);
    const oldest = utcDay(nowMs - 7 * dayMs);
    this.sql.exec('DELETE FROM lease WHERE expires <= ?', nowMs);
    this.sql.exec('DELETE FROM usage WHERE day < ?', oldest);
    this.sql.exec('DELETE FROM spend WHERE day < ?', oldest);
    const active = this.sql.exec('SELECT COUNT(*) AS n FROM lease').toArray()[0].n;
    if (active >= policy.maxActive) return { ok: false, status: 503, code: 'provider_busy', retryAfter: 5 };
    const used = this.sql.exec('SELECT used FROM usage WHERE day = ?', day).toArray()[0]?.used ?? 0;
    if (used >= policy.dailyLimit) return { ok: false, status: 429, code: 'local_quota_exhausted', retryAfter: secondsUntilNextUtcDay(nowMs) };
    if (this.spent(day) >= policy.dailySpendLimitUsd) return { ok: false, status: 429, code: 'quota_exhausted', retryAfter: secondsUntilNextUtcDay(nowMs) };
    const ticket = crypto.randomUUID();
    this.sql.exec('INSERT INTO lease (id, day, expires) VALUES (?, ?, ?)', ticket, day, nowMs + policy.leaseMs);
    this.sql.exec('INSERT INTO usage (day, used) VALUES (?, 1) ON CONFLICT(day) DO UPDATE SET used = used + 1', day);
    return { ok: true, ticket, remaining: policy.dailyLimit - used - 1 };
  }

  release(ticket, refund, cost, nowMs = Date.now()) {
    if (typeof cost === 'number' && Number.isFinite(cost) && cost > 0) {
      this.sql.exec('INSERT INTO spend (day, usd) VALUES (?, ?) ON CONFLICT(day) DO UPDATE SET usd = usd + excluded.usd', utcDay(nowMs), cost);
    }
    if (typeof ticket !== 'string') return false;
    const lease = this.sql.exec('SELECT day FROM lease WHERE id = ?', ticket).toArray()[0];
    if (!lease) return false;
    this.sql.exec('DELETE FROM lease WHERE id = ?', ticket);
    if (refund === true) this.sql.exec('UPDATE usage SET used = used - 1 WHERE day = ? AND used > 0', lease.day);
    return true;
  }

  snapshot(nowMs) {
    const day = utcDay(nowMs);
    const used = this.sql.exec('SELECT used FROM usage WHERE day = ?', day).toArray()[0]?.used ?? 0;
    const active = this.sql.exec('SELECT COUNT(*) AS n FROM lease WHERE expires > ?', nowMs).toArray()[0].n;
    return { day, used, active, spentUsd: this.spent(day) };
  }
}
