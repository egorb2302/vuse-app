import { personalEnvFile, providerKeyName, readExternalKey } from '../src/external-env.mjs';

const personalPath = personalEnvFile();
const openRouterKey = readExternalKey(providerKeyName, personalPath);
const keyResponse = await fetch('https://openrouter.ai/api/v1/key', { headers: { authorization: `Bearer ${openRouterKey}` }, signal: AbortSignal.timeout(10000) });
const keyData = await keyResponse.json();
console.log(JSON.stringify({ provider: 'openrouter', key: providerKeyName, status: keyResponse.status, isFreeTier: keyData.data?.is_free_tier ?? null, limit: keyData.data?.limit ?? null, limitRemaining: keyData.data?.limit_remaining ?? null, limitReset: keyData.data?.limit_reset ?? null, usageDaily: keyData.data?.usage_daily ?? null }));
const accountId = readExternalKey('CLOUDFLARE_ACCOUNT_ID', personalPath);
const cfToken = readExternalKey('CLOUDFLARE_API_TOKEN', personalPath);
const cfResponse = await fetch(`https://api.cloudflare.com/client/v4/accounts/${accountId}/subscriptions`, { headers: { authorization: `Bearer ${cfToken}` }, signal: AbortSignal.timeout(10000) });
const cfData = await cfResponse.json();
console.log(JSON.stringify({ provider: 'cloudflare', status: cfResponse.status, success: cfData.success, plans: Array.isArray(cfData.result) ? cfData.result.map((item) => ({ product: item.rate_plan?.public_name ?? item.rate_plan?.id, state: item.state })) : [] }));
