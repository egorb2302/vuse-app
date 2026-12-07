import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { sqliteAdapter } from '../src/local-server.mjs';
import { QuotaLedger, quotaPolicy, secondsUntilNextUtcDay, utcDay } from '../src/quota.mjs';

const policy = quotaPolicy({ dailyLimit: 3, maxActive: 2, leaseMs: 60000 });
const t0 = Date.parse('2026-11-04T10:00:00Z');

function ledgerAt(path = ':memory:') {
  const database = new DatabaseSync(path);
  return { database, ledger: new QuotaLedger(sqliteAdapter(database)) };
}

test('policy parsing is bounded and fails closed on invalid configuration', () => {
  assert.deepEqual({ ...quotaPolicy({ leaseMs: 60000 }) }, { dailyLimit: 300, maxActive: 2, dailySpendLimitUsd: 0.5, leaseMs: 60000 });
  assert.deepEqual({ ...quotaPolicy({ dailyLimit: '40', maxActive: '1', dailySpendLimitUsd: '0.50', leaseMs: 60000 }) }, { dailyLimit: 40, maxActive: 1, dailySpendLimitUsd: 0.5, leaseMs: 60000 });
  assert.equal(quotaPolicy({ dailySpendLimitUsd: '5.00', leaseMs: 60000 }).dailySpendLimitUsd, 5);
  assert.equal(quotaPolicy({ dailySpendLimitUsd: ' 0.05 ', leaseMs: 60000 }).dailySpendLimitUsd, 0.05);
  assert.equal(quotaPolicy({ dailySpendLimitUsd: 0.25, leaseMs: 60000 }).dailySpendLimitUsd, 0.25);
  assert.equal(quotaPolicy({ dailySpendLimitUsd: '0.01', leaseMs: 60000 }).dailySpendLimitUsd, 0.01);
  const round = quotaPolicy({ dailyLimit: '300', maxActive: '2', dailySpendLimitUsd: '0.50', leaseMs: 60000 });
  assert.deepEqual(quotaPolicy({ ...round }), round, 'a parsed policy survives the Durable Object round trip');
  for (const raw of [{ dailyLimit: '0' }, { dailyLimit: '501' }, { dailyLimit: '1e3' }, { dailyLimit: '-1' }, { dailyLimit: 'twenty' }, { maxActive: '5' }, { maxActive: '0' }, { maxActive: '1.5' }, { dailySpendLimitUsd: '0' }, { dailySpendLimitUsd: '0.00' }, { dailySpendLimitUsd: '0.009' }, { dailySpendLimitUsd: '0.0000001' },{ dailySpendLimitUsd: '5.01' }, { dailySpendLimitUsd: '50' }, { dailySpendLimitUsd: '-0.5' }, { dailySpendLimitUsd: '1e-1' }, { dailySpendLimitUsd: '$0.50' }, { dailySpendLimitUsd: '0,50' }, { dailySpendLimitUsd: '.5' }, { dailySpendLimitUsd: 'half' }, { dailySpendLimitUsd: 'NaN' }, { dailySpendLimitUsd: 'Infinity' }]) {
    assert.equal(quotaPolicy({ ...raw, leaseMs: 60000 }), null, JSON.stringify(raw));
  }
  assert.equal(quotaPolicy({ leaseMs: 10 }), null);
});

const spendPolicy = quotaPolicy({ dailyLimit: 10, maxActive: 2, dailySpendLimitUsd: '0.50', leaseMs: 60000 });

test('the daily spend cap refuses new checks once reached and records billed failures too', () => {
  const { ledger } = ledgerAt();
  const first = ledger.reserve(t0, spendPolicy);
  assert.equal(first.ok, true);
  assert.equal(ledger.release(first.ticket, false, 0.3, t0), true);
  const second = ledger.reserve(t0, spendPolicy);
  assert.equal(second.ok, true, 'below the cap a check may start');
  ledger.release(second.ticket, false, 0.2, t0);
  assert.equal(ledger.snapshot(t0).spentUsd, 0.5);
  const refused = ledger.reserve(t0, spendPolicy);
  assert.deepEqual(refused, { ok: false, status: 429, code: 'quota_exhausted', retryAfter: 14 * 3600 });
  assert.equal(ledger.snapshot(t0).used, 2, 'a refusal takes no slot');
  assert.equal(ledger.snapshot(t0).active, 0);
  const other = ledgerAt().ledger;
  const failed = other.reserve(t0, spendPolicy);
  other.release(failed.ticket, false, 0.6, t0);
  assert.equal(other.reserve(t0, spendPolicy).code, 'quota_exhausted', 'one billed failure over the cap closes the day');
});

test('spend is recorded even after the lease expired, and invalid or zero costs are ignored', () => {
  const { ledger } = ledgerAt();
  const held = ledger.reserve(t0, spendPolicy);
  ledger.reserve(t0 + 60000, spendPolicy);
  assert.equal(ledger.release(held.ticket, false, 0.1, t0 + 60001), false, 'the expired lease is gone');
  assert.equal(ledger.snapshot(t0 + 60001).spentUsd, 0.1, 'its cost still counts');
  for (const cost of [0, -1, Number.NaN, Number.POSITIVE_INFINITY, '0.2', null, undefined]) ledger.release('none', false, cost, t0);
  assert.equal(ledger.snapshot(t0).spentUsd, 0.1);
  const refunded = ledger.reserve(t0, spendPolicy);
  ledger.release(refunded.ticket, true, undefined, t0);
  assert.equal(ledger.snapshot(t0).spentUsd, 0.1);
});

test('spend rolls over at UTC midnight, is pruned with the counter and survives a restart', () => {
  const dir = mkdtempSync(join(tmpdir(), 'vuse-spend-'));
  try {
    const path = join(dir, 'quota.sqlite');
    const first = ledgerAt(path);
    first.ledger.release(first.ledger.reserve(t0, spendPolicy).ticket, false, 0.5, t0);
    assert.equal(first.ledger.reserve(t0, spendPolicy).code, 'quota_exhausted');
    first.database.close();
    const second = ledgerAt(path);
    assert.equal(second.ledger.reserve(t0, spendPolicy).code, 'quota_exhausted', 'the cap persists across a restart');
    const nextDay = Date.parse('2026-11-05T00:00:00Z');
    assert.equal(second.ledger.reserve(nextDay - 1, spendPolicy).code, 'quota_exhausted');
    const fresh = second.ledger.reserve(nextDay, spendPolicy);
    assert.equal(fresh.ok, true);
    assert.equal(second.ledger.snapshot(nextDay).spentUsd, 0);
    second.ledger.release(fresh.ticket, false, 0.01, nextDay + 9 * 86400000);
    second.ledger.reserve(nextDay + 9 * 86400000, spendPolicy);
    assert.deepEqual(second.database.prepare('SELECT day FROM spend ORDER BY day').all().map((row) => row.day), ['2026-11-14']);
    second.database.close();
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

test('the count limit is checked before the spend cap', () => {
  const { ledger } = ledgerAt();
  const tight = quotaPolicy({ dailyLimit: 1, maxActive: 2, dailySpendLimitUsd: '0.10', leaseMs: 60000 });
  ledger.release(ledger.reserve(t0, tight).ticket, false, 0.2, t0);
  assert.equal(ledger.reserve(t0, tight).code, 'local_quota_exhausted');
});

test('daily limit, concurrency leases, refunds and lease expiry', () => {
  const { ledger } = ledgerAt();
  const first = ledger.reserve(t0, policy);
  const second = ledger.reserve(t0, policy);
  assert.equal(first.ok && second.ok, true);
  assert.deepEqual(ledger.reserve(t0, policy), { ok: false, status: 503, code: 'provider_busy', retryAfter: 5 });
  assert.equal(ledger.release(first.ticket, true), true);
  assert.equal(ledger.release(first.ticket, true), false, 'a ticket is released once');
  assert.equal(ledger.snapshot(t0).used, 1);
  const third = ledger.reserve(t0, policy);
  assert.equal(third.ok, true);
  ledger.release(third.ticket, false);
  ledger.release(second.ticket, false);
  const fourth = ledger.reserve(t0, policy);
  assert.equal(fourth.ok, true);
  assert.equal(fourth.remaining, 0);
  ledger.release(fourth.ticket, false);
  const exhausted = ledger.reserve(t0, policy);
  assert.equal(exhausted.ok, false);
  assert.equal(exhausted.code, 'local_quota_exhausted');
  assert.equal(exhausted.status, 429);
  assert.equal(exhausted.retryAfter, 14 * 3600);
  const stuck = ledgerAt().ledger;
  stuck.reserve(t0, policy);
  stuck.reserve(t0, policy);
  assert.equal(stuck.reserve(t0 + 59999, policy).code, 'provider_busy');
  assert.equal(stuck.reserve(t0 + 60000, policy).ok, true, 'expired leases free their slot without a refund');
  assert.equal(stuck.snapshot(t0 + 60000).used, 3);
  assert.equal(ledger.release('not-a-ticket', true), false);
  assert.equal(ledger.release(undefined, true), false);
});

test('the day rolls over at UTC midnight and old rows are pruned', () => {
  const { ledger, database } = ledgerAt();
  for (let index = 0; index < 3; index += 1) ledger.release(ledger.reserve(t0, policy).ticket, false);
  assert.equal(ledger.reserve(t0, policy).ok, false);
  const nextDay = Date.parse('2026-11-05T00:00:00Z');
  assert.equal(ledger.reserve(nextDay - 1, policy).ok, false);
  assert.equal(ledger.reserve(nextDay, policy).ok, true);
  ledger.reserve(nextDay + 9 * 86400000, policy);
  assert.deepEqual(database.prepare('SELECT day FROM usage ORDER BY day').all().map((row) => row.day), ['2026-11-14']);
  assert.equal(utcDay(nextDay), '2026-11-05');
  assert.equal(secondsUntilNextUtcDay(nextDay - 1000), 1);
  assert.equal(secondsUntilNextUtcDay(nextDay), 86400);
});

test('a restart on the same database keeps the daily gate', () => {
  const dir = mkdtempSync(join(tmpdir(), 'vuse-quota-'));
  try {
    const path = join(dir, 'quota.sqlite');
    const first = ledgerAt(path);
    for (let index = 0; index < 3; index += 1) first.ledger.release(first.ledger.reserve(t0, policy).ticket, false);
    first.database.close();
    const second = ledgerAt(path);
    assert.equal(second.ledger.reserve(t0, policy).code, 'local_quota_exhausted');
    second.database.close();
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});
