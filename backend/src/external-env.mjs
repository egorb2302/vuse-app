import { readFileSync } from 'node:fs';

export const providerKeyName = 'OPENROUTER_PAID_API_KEY';
export const personalEnvDefault = 'D:/Vibecoding/_personal.env';

export function personalEnvFile(env = process.env) {
  return env.VUSE_PERSONAL_ENV ?? personalEnvDefault;
}

export function readExternalKey(name, path, { preferEnvironment = true } = {}) {
  if (preferEnvironment && process.env[name]) return process.env[name];
  const content = readFileSync(path, 'utf8');
  for (const line of content.split(/\r?\n/)) {
    const match = line.match(/^\s*([A-Z0-9_]+)\s*=\s*(.*?)\s*$/);
    if (match?.[1] === name) {
      const value = match[2].replace(/^(['"])(.*)\1$/, '$2');
      if (value) return value;
    }
  }
  throw new Error('required_key_missing');
}

export function readProviderKey(options) {
  return readExternalKey(providerKeyName, personalEnvFile(), options);
}
