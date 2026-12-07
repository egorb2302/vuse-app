import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { personalEnvFile, providerKeyName, readExternalKey } from '../backend/src/external-env.mjs';

const backend = fileURLToPath(new URL('../backend/', import.meta.url));
export const personal = personalEnvFile();
export const names = Object.freeze([
  'CLOUDFLARE_ACCOUNT_ID',
  'CLOUDFLARE_API_TOKEN',
  'VUSE_GATEWAY_TOKEN',
  'VUSE_SESSION_SECRET',
  providerKeyName,
]);

function key(name) {
  return readExternalKey(name, personal, { preferEnvironment: false });
}

export function safe(value) {
  let output = String(value ?? '');
  for (const name of names) {
    let secret = '';
    try { secret = key(name); } catch {}
    if (secret) output = output.replaceAll(secret, '[' + name + ']');
  }
  return output;
}

async function inspect() {
  const account = key('CLOUDFLARE_ACCOUNT_ID');
  const token = key('CLOUDFLARE_API_TOKEN');
  const checks = [
    ['workers', 'workers/scripts', 'vuse-api-core', 'id'],
    ['pages', 'pages/projects', 'vuse-api', 'name'],
  ];
  let ready = true;
  for (const [kind, path, name, field] of checks) {
    const response = await fetch('https://api.cloudflare.com/client/v4/accounts/' + account + '/' + path, {
      headers: { authorization: 'Bearer ' + token },
      signal: AbortSignal.timeout(15000),
    });
    const body = await response.json();
    const allowed = response.ok && body.success === true && Array.isArray(body.result);
    const exists = allowed && body.result.some((item) => item[field] === name);
    console.log(JSON.stringify({ kind, status: response.status, allowed, target: name, exists, errors: body.errors?.map((error) => error.code) ?? [] }));
    if (!allowed || exists) ready = false;
  }
  process.exitCode = ready ? 0 : 1;
}

if (import.meta.main) {
  const [command, ...args] = process.argv.slice(2);
  try {
    if (command === 'inspect') {
      await inspect();
    } else {
      if (!['check', 'token', 'session-secret', 'deploy', 'smoke'].includes(command)) throw new Error('unsupported_operator_command');
      const result = spawnSync(process.execPath, ['scripts/cloudflare.mjs', command, ...args], {
        cwd: backend,
        env: process.env,
        encoding: 'utf8',
        timeout: 300000,
        maxBuffer: 2 * 1024 * 1024,
      });
      process.stdout.write(safe(result.stdout));
      process.stderr.write(safe(result.stderr));
      if (result.error) console.error(safe(result.error.message));
      process.exitCode = result.status ?? 1;
    }
  } catch (error) {
    console.error(safe(error.message));
    process.exitCode = 1;
  }
}
