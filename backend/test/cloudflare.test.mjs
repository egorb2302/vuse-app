import test from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { deployPlan, pagesProjectNames, pagesSteps, pagesProject, quotaConfigProblems, secretBulkArgs, signInConfigProblems, workerName, workerScriptNames, workerSecrets, workerSecretSources, workerSecretValues } from '../scripts/cloudflare.mjs';
import { personalEnvDefault, personalEnvFile, providerKeyName, readProviderKey } from '../src/external-env.mjs';

const web = '123456789012-abcdefghijklmnopqrstuvwxyz012345.apps.googleusercontent.com';
const android = '123456789012-zyxwvutsrqponmlkjihgfedcba543210.apps.googleusercontent.com';

test('sign-in configuration is validated and the session secret is never a plain var', () => {
  assert.ok(workerSecrets.includes('VUSE_SESSION_SECRET'));
  assert.deepEqual(signInConfigProblems({ GOOGLE_WEB_CLIENT_ID: '', GOOGLE_ANDROID_CLIENT_IDS: '', VUSE_USER_DAILY_LIMIT: '10' }), []);
  assert.deepEqual(signInConfigProblems({ GOOGLE_WEB_CLIENT_ID: web, GOOGLE_ANDROID_CLIENT_IDS: `${android}, ${android}`, VUSE_USER_DAILY_LIMIT: '5' }), []);
  assert.equal(signInConfigProblems({ GOOGLE_WEB_CLIENT_ID: 'my-client' }).length, 1);
  assert.equal(signInConfigProblems({ GOOGLE_WEB_CLIENT_ID: web, GOOGLE_ANDROID_CLIENT_IDS: 'x' }).length, 1);
  assert.equal(signInConfigProblems({ GOOGLE_WEB_CLIENT_ID: web, GOOGLE_ANDROID_CLIENT_IDS: ', ,' }).length, 1);
  assert.equal(signInConfigProblems({ GOOGLE_ANDROID_CLIENT_IDS: android }).length, 1);
  assert.equal(signInConfigProblems({ VUSE_USER_DAILY_LIMIT: '0' }).length, 1);
  const config = JSON.parse(readFileSync(new URL('../wrangler.jsonc', import.meta.url), 'utf8'));
  assert.deepEqual(signInConfigProblems(config.vars), []);
  for (const name of workerSecrets) assert.equal(Object.hasOwn(config.vars, name), false, name);
});

const script = join(dirname(fileURLToPath(import.meta.url)), '../scripts/cloudflare.mjs');

test('Pages project creation bypasses agent delegation and never deploys over an existing project silently', () => {
  const fresh = pagesSteps(['other-site'], false);
  assert.deepEqual(fresh[0], ['pages', 'project', 'create', pagesProject, '--production-branch', 'main', '--force']);
  assert.deepEqual(fresh[1], ['pages', 'deploy', 'public', '--project-name', pagesProject, '--branch', 'main']);
  assert.throws(() => pagesSteps([pagesProject], false), /already exists/);
  assert.deepEqual(pagesSteps([pagesProject], true), [fresh[1]]);
});

test('the wrangler project list is parsed from JSON output after banner lines', () => {
  assert.deepEqual(pagesProjectNames('\n ⛅️ wrangler 4.157.0\n[\n  { "Project Name": "pathmemo", "Project Domains": "pathmemo.pages.dev" },\n  { "Project Name": "vuse-api" }\n]\n'), ['pathmemo', 'vuse-api']);
  assert.throws(() => pagesProjectNames('error: not logged in'), /could not read/);
});

test('an existing Worker gets the new secrets before the new code; only a new Worker is deployed first', () => {
  assert.deepEqual([...secretBulkArgs], ['secret', 'bulk', '--name', workerName]);
  const existing = deployPlan(['other-worker', workerName], [pagesProject], true);
  assert.deepEqual(existing.map((args) => [...args]), [[...secretBulkArgs], ['deploy'], ['pages', 'deploy', 'public', '--project-name', pagesProject, '--branch', 'main']]);
  assert.equal(existing[0], secretBulkArgs);
  const fresh = deployPlan(['other-worker'], ['other-site'], false);
  assert.deepEqual(fresh.map((args) => [...args]), [['deploy'], [...secretBulkArgs], ...pagesSteps(['other-site'], false)]);
  assert.throws(() => deployPlan([workerName], [pagesProject], false), /already exists/);
});

test('the Worker list is read from the Cloudflare API answer and an unreadable answer stops the deploy', () => {
  assert.deepEqual(workerScriptNames({ success: true, errors: [], result: [{ id: workerName, tag: 'x' }, { id: 'other' }] }), [workerName, 'other']);
  assert.deepEqual(workerScriptNames({ success: true, result: [] }), []);
  for (const body of [null, {}, { success: false, result: [] }, { success: true, result: null }, { success: true, result: [{ tag: 'no-id' }] }]) {
    assert.throws(() => workerScriptNames(body), /could not read the Worker list/, JSON.stringify(body));
  }
});

test('deploy refuses to run without the explicit coordination flag and touches no credentials', () => {
  const result = spawnSync(process.execPath, [script, 'deploy'], { encoding: 'utf8', env: { ...process.env, VUSE_PERSONAL_ENV: 'Z:/missing/personal.env' } });
  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /confirm-external-deploy/);
  assert.doesNotMatch(result.stderr, /required_key_missing|ENOENT/);
});

test('the paid and capped configuration ships in wrangler.jsonc and the deploy check rejects a missing or invalid spend cap', () => {
  const { vars } = JSON.parse(readFileSync(new URL('../wrangler.jsonc', import.meta.url), 'utf8'));
  assert.deepEqual([vars.VUSE_DAILY_LIMIT, vars.VUSE_USER_DAILY_LIMIT, vars.VUSE_MAX_ACTIVE, vars.VUSE_DAILY_SPEND_LIMIT_USD], ['300', '10', '2', '0.50']);
  assert.deepEqual(quotaConfigProblems(vars), []);
  const { VUSE_DAILY_SPEND_LIMIT_USD, ...withoutCap } = vars;
  assert.equal(VUSE_DAILY_SPEND_LIMIT_USD, '0.50');
  assert.match(quotaConfigProblems(withoutCap).join(' '), /must be set/);
  for (const bad of ['0', '5.5', 'unlimited', '']) assert.equal(quotaConfigProblems({ ...vars, VUSE_DAILY_SPEND_LIMIT_USD: bad }).length > 0, true, bad);
  assert.equal(quotaConfigProblems({ ...vars, VUSE_DAILY_LIMIT: '501' }).length, 1);
});

function withEnvFile(content, run) {
  const dir = mkdtempSync(join(tmpdir(), 'vuse-cf-key-'));
  try {
    const path = join(dir, 'personal.env');
    writeFileSync(path, content);
    return run(path);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}

test('the provider key is OPENROUTER_PAID_API_KEY from the personal env file and keeps the Worker secret name', () => {
  assert.equal(providerKeyName, 'OPENROUTER_PAID_API_KEY');
  assert.equal(personalEnvDefault, 'D:/Vibecoding/_personal.env');
  assert.equal(personalEnvFile({}), 'D:/Vibecoding/_personal.env');
  assert.equal(personalEnvFile({ VUSE_PERSONAL_ENV: 'Z:/other.env' }), 'Z:/other.env');
  assert.equal(workerSecretSources.OPENROUTER_API_KEY, 'OPENROUTER_PAID_API_KEY');
  assert.deepEqual(Object.keys(workerSecretSources), [...workerSecrets]);
  const token = 't'.repeat(40);
  withEnvFile(`OPENROUTER_API_KEY=old-shared-name\nOPENROUTER_PAID_API_KEY=paid-value\nVUSE_GATEWAY_TOKEN=${token}\n`, (path) => {
    assert.deepEqual(workerSecretValues(path), { OPENROUTER_API_KEY: 'paid-value', VUSE_GATEWAY_TOKEN: token });
    const saved = process.env.VUSE_PERSONAL_ENV;
    process.env.VUSE_PERSONAL_ENV = path;
    try {
      assert.equal(readProviderKey({ preferEnvironment: false }), 'paid-value');
    } finally {
      if (saved === undefined) delete process.env.VUSE_PERSONAL_ENV;
      else process.env.VUSE_PERSONAL_ENV = saved;
    }
  });
  withEnvFile(`OPENROUTER_API_KEY=old-shared-name\nVUSE_GATEWAY_TOKEN=${token}\n`, (path) => {
    assert.throws(() => workerSecretValues(path), /required_key_missing/, 'the old key name is never used as a fallback');
  });
  withEnvFile(`OPENROUTER_PAID_API_KEY=paid-value\nVUSE_GATEWAY_TOKEN=${token}\nVUSE_SESSION_SECRET=${'s'.repeat(40)}\n`, (path) => {
    assert.equal(workerSecretValues(path).VUSE_SESSION_SECRET, 's'.repeat(40));
  });
});

test('the operator wrapper redacts the paid key read from the personal env file and no longer reads the shared file', async () => {
  const saved = process.env.VUSE_PERSONAL_ENV;
  const dir = mkdtempSync(join(tmpdir(), 'vuse-operator-'));
  const path = join(dir, 'personal.env');
  writeFileSync(path, 'OPENROUTER_API_KEY=old-shared-name-value\nOPENROUTER_PAID_API_KEY=sk-or-paid-test-value\nVUSE_GATEWAY_TOKEN=gateway-test-value-0123456789abcdef\n');
  process.env.VUSE_PERSONAL_ENV = path;
  try {
    const operator = await import(`${pathToFileURL(join(dirname(fileURLToPath(import.meta.url)), '../../tool/cloudflare_operator.mjs')).href}?case=redaction`);
    assert.ok(operator.names.includes('OPENROUTER_PAID_API_KEY'));
    assert.equal(operator.names.includes('OPENROUTER_API_KEY'), false);
    assert.equal(operator.personal, path);
    assert.equal(operator.safe('upload sk-or-paid-test-value and gateway-test-value-0123456789abcdef'), 'upload [OPENROUTER_PAID_API_KEY] and [VUSE_GATEWAY_TOKEN]');
  } finally {
    if (saved === undefined) delete process.env.VUSE_PERSONAL_ENV;
    else process.env.VUSE_PERSONAL_ENV = saved;
    rmSync(dir, { recursive: true, force: true });
  }
  const source = readFileSync(new URL('../../tool/cloudflare_operator.mjs', import.meta.url), 'utf8');
  assert.doesNotMatch(source, /_shared\.env|VUSE_EXTERNAL_ENV/);
});
