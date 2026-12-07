import { spawnSync } from 'node:child_process';
import { randomBytes } from 'node:crypto';
import { appendFileSync, readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { parseArgs } from 'node:util';
import { personalEnvFile, providerKeyName, readExternalKey } from '../src/external-env.mjs';
import { httpLimits } from '../src/http.mjs';
import { quotaPolicy } from '../src/quota.mjs';

const backend = join(dirname(fileURLToPath(import.meta.url)), '..');
const wrangler = join(backend, 'node_modules/wrangler/bin/wrangler.js');
const pagesDir = join(backend, 'cloudflare/pages');
const personalEnv = personalEnvFile();
export const workerName = 'vuse-api-core';
export const pagesProject = 'vuse-api';
export const workerSecrets = Object.freeze(['OPENROUTER_API_KEY', 'VUSE_GATEWAY_TOKEN', 'VUSE_SESSION_SECRET']);
export const workerSecretSources = Object.freeze({ OPENROUTER_API_KEY: providerKeyName, VUSE_GATEWAY_TOKEN: 'VUSE_GATEWAY_TOKEN', VUSE_SESSION_SECRET: 'VUSE_SESSION_SECRET' });
const clientIdPattern = /^[0-9]+-[0-9a-z]+\.apps\.googleusercontent\.com$/;

export function quotaConfigProblems(vars = {}) {
  const problems = [];
  if (String(vars.VUSE_DAILY_SPEND_LIMIT_USD ?? '').trim() === '') problems.push('VUSE_DAILY_SPEND_LIMIT_USD must be set');
  if (!quotaPolicy({ dailyLimit: vars.VUSE_DAILY_LIMIT, maxActive: vars.VUSE_MAX_ACTIVE, dailySpendLimitUsd: vars.VUSE_DAILY_SPEND_LIMIT_USD, leaseMs: httpLimits.requestTimeoutMs + 10000 })) problems.push('VUSE_DAILY_LIMIT, VUSE_MAX_ACTIVE or VUSE_DAILY_SPEND_LIMIT_USD is out of range');
  return problems;
}

export function workerSecretValues(path = personalEnv) {
  const secrets = { OPENROUTER_API_KEY: fileKey(workerSecretSources.OPENROUTER_API_KEY, path), VUSE_GATEWAY_TOKEN: fileKey(workerSecretSources.VUSE_GATEWAY_TOKEN, path) };
  if (secrets.VUSE_GATEWAY_TOKEN.length < 32) throw new Error('VUSE_GATEWAY_TOKEN is shorter than 32 characters');
  if (hasKey(path, workerSecretSources.VUSE_SESSION_SECRET)) {
    secrets.VUSE_SESSION_SECRET = fileKey(workerSecretSources.VUSE_SESSION_SECRET, path);
    if (secrets.VUSE_SESSION_SECRET.length < 32) throw new Error('VUSE_SESSION_SECRET is shorter than 32 characters');
  }
  return secrets;
}

export function signInConfigProblems(vars = {}) {
  const problems = [];
  const web = vars.GOOGLE_WEB_CLIENT_ID ?? '';
  const rawAndroid = String(vars.GOOGLE_ANDROID_CLIENT_IDS ?? '');
  const android = rawAndroid.trim() === '' ? [] : rawAndroid.split(',').map((value) => value.trim());
  if (web !== '' && !clientIdPattern.test(web)) problems.push('GOOGLE_WEB_CLIENT_ID must be a Google OAuth client id or empty');
  if (android.some((id) => !clientIdPattern.test(id))) problems.push('GOOGLE_ANDROID_CLIENT_IDS must be comma-separated Google OAuth client ids');
  if (web === '' && android.length > 0) problems.push('GOOGLE_ANDROID_CLIENT_IDS needs GOOGLE_WEB_CLIENT_ID');
  const userLimit = vars.VUSE_USER_DAILY_LIMIT;
  if (userLimit !== undefined && !/^[1-9]\d*$/.test(String(userLimit))) problems.push('VUSE_USER_DAILY_LIMIT must be a positive integer');
  return problems;
}

function wranglerEnv(credentials) {
  const env = { ...process.env, WRANGLER_SEND_METRICS: 'false' };
  delete env.CLOUDFLARE_API_TOKEN;
  delete env.CLOUDFLARE_ACCOUNT_ID;
  return credentials ? { ...env, ...credentials } : env;
}

function run(args, { cwd = backend, credentials, input, capture = false } = {}) {
  console.log(`> wrangler ${args.join(' ')}`);
  const result = spawnSync(process.execPath, [wrangler, ...args], { cwd, env: wranglerEnv(credentials), input, encoding: 'utf8', stdio: [input === undefined ? 'ignore' : 'pipe', capture ? 'pipe' : 'inherit', 'inherit'] });
  if (result.status !== 0) throw new Error(`wrangler ${args.slice(0, 3).join(' ')} exited with ${result.status}`);
  return result.stdout ?? '';
}

function fileKey(name, path) {
  return readExternalKey(name, path, { preferEnvironment: false });
}

export function pagesSteps(existingNames, reusePagesProject) {
  const exists = existingNames.includes(pagesProject);
  if (exists && !reusePagesProject) throw new Error(`Pages project ${pagesProject} already exists in this account; confirm it is the vuse proxy and rerun with --reuse-pages-project`);
  const deployArgs = ['pages', 'deploy', 'public', '--project-name', pagesProject, '--branch', 'main'];
  return exists ? [deployArgs] : [['pages', 'project', 'create', pagesProject, '--production-branch', 'main', '--force'], deployArgs];
}

export const secretBulkArgs = Object.freeze(['secret', 'bulk', '--name', workerName]);

export function deployPlan(workerNames, pagesNames, reusePagesProject) {
  const worker = workerNames.includes(workerName) ? [secretBulkArgs, ['deploy']] : [['deploy'], secretBulkArgs];
  return [...worker, ...pagesSteps(pagesNames, reusePagesProject)];
}

export function workerScriptNames(body) {
  if (body?.success !== true || !Array.isArray(body.result) || body.result.some((script) => typeof script?.id !== 'string')) throw new Error('could not read the Worker list');
  return body.result.map((script) => script.id);
}

async function listWorkers(credentials) {
  const response = await fetch(`https://api.cloudflare.com/client/v4/accounts/${encodeURIComponent(credentials.CLOUDFLARE_ACCOUNT_ID)}/workers/scripts`, { headers: { authorization: `Bearer ${credentials.CLOUDFLARE_API_TOKEN}` }, signal: AbortSignal.timeout(15000) });
  if (!response.ok) throw new Error(`could not read the Worker list: HTTP ${response.status}`);
  return workerScriptNames(await response.json().catch(() => null));
}

export function pagesProjectNames(listOutput) {
  const start = listOutput.indexOf('[');
  if (start < 0) throw new Error('could not read the Pages project list');
  return JSON.parse(listOutput.slice(start)).map((project) => project['Project Name']);
}

function readJsonc(path) {
  return JSON.parse(readFileSync(path, 'utf8'));
}

function hasKey(path, name) {
  try {
    return fileKey(name, path).length > 0;
  } catch {
    return false;
  }
}

function check() {
  const config = readJsonc(join(backend, 'wrangler.jsonc'));
  const pages = readJsonc(join(pagesDir, 'wrangler.jsonc'));
  const problems = [];
  if (config.name !== workerName) problems.push('worker name');
  if (config.workers_dev !== false || config.preview_urls !== false) problems.push('worker must not expose workers.dev or preview URLs');
  if (!config.migrations?.some((migration) => migration.new_sqlite_classes?.includes('QuotaGate'))) problems.push('QuotaGate must be a SQLite-backed Durable Object');
  if (config.migrations?.some((migration) => migration.new_classes)) problems.push('key-value Durable Objects need a paid plan');
  if (pages.services?.[0]?.service !== workerName || pages.services?.[0]?.binding !== 'API') problems.push('Pages service binding');
  for (const name of workerSecrets) if (config.vars && Object.hasOwn(config.vars, name)) problems.push(`${name} must be a secret, not a var`);
  problems.push(...signInConfigProblems(config.vars));
  problems.push(...quotaConfigProblems(config.vars));
  if (problems.length) throw new Error(`config check failed: ${problems.join('; ')}`);
  run(['deploy', '--dry-run', '--outdir', '.wrangler/dry-run']);
  const syntax = spawnSync(process.execPath, ['--check', join(pagesDir, 'public/_worker.js')], { stdio: 'inherit' });
  if (syntax.status !== 0) throw new Error('Pages proxy syntax check failed');
  const signIn = Boolean(config.vars?.GOOGLE_WEB_CLIENT_ID) && hasKey(personalEnv, 'VUSE_SESSION_SECRET');
  const sourceKeys = [...Object.values(workerSecretSources), 'CLOUDFLARE_ACCOUNT_ID', 'CLOUDFLARE_API_TOKEN'];
  console.log(JSON.stringify({ check: 'ok', worker: workerName, pagesProject, secretsNeeded: workerSecrets, secretSources: workerSecretSources, sourceFile: personalEnv, present: Object.fromEntries(sourceKeys.map((name) => [name, hasKey(personalEnv, name)])), spendLimitUsd: config.vars.VUSE_DAILY_SPEND_LIMIT_USD, signInConfigured: signIn }, null, 2));
}

function randomSecret(name, write) {
  if (hasKey(personalEnv, name)) {
    console.log(JSON.stringify({ [name]: 'already_present', file: personalEnv }));
    return;
  }
  if (!write) {
    console.log(JSON.stringify({ [name]: 'missing', next: `rerun with --write to append a new random ${name} to the personal env file; the value is never printed` }));
    return;
  }
  appendFileSync(personalEnv, `\n${name}=${randomBytes(32).toString('base64url')}\n`);
  console.log(JSON.stringify({ [name]: 'written', file: personalEnv }));
}

async function deploy(confirmed, reusePagesProject) {
  if (!confirmed) throw new Error('external deployment needs --confirm-external-deploy; it is a coordinated owner step');
  const credentials = { CLOUDFLARE_ACCOUNT_ID: fileKey('CLOUDFLARE_ACCOUNT_ID', personalEnv), CLOUDFLARE_API_TOKEN: fileKey('CLOUDFLARE_API_TOKEN', personalEnv) };
  const secrets = workerSecretValues();
  check();
  const pagesNames = pagesProjectNames(run(['pages', 'project', 'list', '--json'], { cwd: pagesDir, credentials, capture: true }));
  const plan = deployPlan(await listWorkers(credentials), pagesNames, reusePagesProject);
  for (const args of plan) {
    if (args === secretBulkArgs) run(args, { credentials, input: JSON.stringify(secrets) });
    else run(args, { cwd: args[0] === 'pages' ? pagesDir : backend, credentials });
  }
  console.log(JSON.stringify({ deploy: 'submitted', next: `node scripts/cloudflare.mjs smoke --url https://${pagesProject}.pages.dev (use the URL wrangler printed if the project name was taken)` }));
}

async function smoke(url, withInference) {
  if (!url || !/^https:\/\/[^/?#]+$/.test(url)) throw new Error('smoke needs --url https://host');
  const results = {};
  const health = await fetch(`${url}/health`, { signal: AbortSignal.timeout(15000) });
  results.health = { status: health.status, body: await health.json().catch(() => null) };
  const anonymous = await fetch(`${url}/assess`, { method: 'POST', headers: { 'content-type': 'application/json' }, body: '{}', signal: AbortSignal.timeout(15000) });
  results.anonymous = { status: anonymous.status, code: (await anonymous.json().catch(() => null))?.error?.code ?? null };
  const authorization = `Bearer ${fileKey('VUSE_GATEWAY_TOKEN', personalEnv)}`;
  const invalid = await fetch(`${url}/assess`, { method: 'POST', headers: { 'content-type': 'application/json', authorization }, body: '{}', signal: AbortSignal.timeout(15000) });
  results.invalidAuthorized = { status: invalid.status, code: (await invalid.json().catch(() => null))?.error?.code ?? null };
  if (withInference) {
    const started = Date.now();
    const live = await fetch(`${url}/assess`, { method: 'POST', headers: { 'content-type': 'application/json', authorization }, body: JSON.stringify({ goal: 'What does a nil error tell you in this example?', source: 'In this example, app.Run() executes first and returns an error value. If err is nil, no error was returned.', answer: 'A nil error means app.Run() did not report a problem.' }), signal: AbortSignal.timeout(60000) });
    const body = await live.json().catch(() => null);
    results.inference = { status: live.status, ms: Date.now() - started, code: body?.error?.code ?? null, kinds: body?.assessment?.findings?.map((finding) => finding.kind) ?? null, model: body?.model ?? null, actualCost: body?.actualCost ?? null, checksLeft: live.headers.get('x-vuse-checks-left'), checksReset: live.headers.get('x-vuse-checks-reset'), checkSpent: live.headers.get('x-vuse-check-spent') };
  }
  const signIn = await fetch(`${url}/auth/google`, { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ idToken: 'not.a.token' }), signal: AbortSignal.timeout(15000) });
  results.signInRejectsGarbage = { status: signIn.status, code: (await signIn.json().catch(() => null))?.error?.code ?? null };
  const signInOk = results.health.body?.signIn === true ? results.signInRejectsGarbage.status === 401 : results.signInRejectsGarbage.status === 503;
  const passed = results.health.status === 200 && results.anonymous.status === 401 && results.invalidAuthorized.status === 400 && signInOk && (!withInference || results.inference.status === 200);
  console.log(JSON.stringify({ smoke: passed ? 'ok' : 'failed', results }, null, 2));
  return passed ? 0 : 1;
}

if (import.meta.main) {
  const { values, positionals } = parseArgs({ allowPositionals: true, options: { write: { type: 'boolean' }, 'confirm-external-deploy': { type: 'boolean' }, 'reuse-pages-project': { type: 'boolean' }, url: { type: 'string' }, 'with-inference': { type: 'boolean' } } });
  const command = positionals[0] ?? 'check';
  if (command === 'check') check();
  else if (command === 'token') randomSecret('VUSE_GATEWAY_TOKEN', values.write === true);
  else if (command === 'session-secret') randomSecret('VUSE_SESSION_SECRET', values.write === true);
  else if (command === 'deploy') await deploy(values['confirm-external-deploy'] === true, values['reuse-pages-project'] === true);
  else if (command === 'smoke') process.exitCode = await smoke(values.url, values['with-inference'] === true);
  else throw new Error(`unknown command ${command}`);
}
