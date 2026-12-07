import { AssessmentError, assessmentSchema, learnerRecord, parseAssessment, systemPromptFor, unitScheme, validateInput } from './assessment.mjs';

export const allowedModels = Object.freeze(['google/gemma-4-26b-a4b-it']);

export const openRouterBase = 'https://openrouter.ai/api/v1';

export const providerLimits = Object.freeze({
  catalogTimeoutMs: 8000,
  completionTimeoutMs: 40000,
  catalogMaxBytes: 65536,
  completionMaxBytes: 100000,
  errorMaxBytes: 16384,
  catalogTtlMs: 300000,
  maxTokens: 1800,
  promptTokenMargin: 512,
});

export const maxPricePerMillion = Object.freeze({ prompt: 0.10, completion: 0.35 });
export const maxPricePerToken = Object.freeze({ prompt: 0.10e-6, completion: 0.35e-6 });

const tokenPriceCaps = Object.freeze({
  prompt: maxPricePerToken.prompt,
  completion: maxPricePerToken.completion,
  internal_reasoning: maxPricePerToken.completion,
  input_cache_read: maxPricePerToken.prompt,
  input_cache_write: maxPricePerToken.prompt,
});

function price(value) {
  if (typeof value === 'number') return Number.isFinite(value) && value >= 0 ? value : null;
  if (typeof value !== 'string' || !/^(?:\d+(?:\.\d+)?|\.\d+)(?:[eE][-+]?\d+)?$/.test(value)) return null;
  const amount = Number(value);
  return Number.isFinite(amount) ? amount : null;
}

export function isWithinPriceCaps(pricing) {
  if (!pricing || typeof pricing !== 'object' || Array.isArray(pricing)) return false;
  if (price(pricing.prompt) === null || price(pricing.completion) === null) return false;
  for (const [key, value] of Object.entries(pricing)) {
    if (key === 'discount' || value === null || value === undefined) continue;
    const amount = price(value);
    if (amount === null) return false;
    if (Object.hasOwn(tokenPriceCaps, key) ? amount > tokenPriceCaps[key] : amount !== 0) return false;
  }
  return true;
}

export function pricedRoute(catalog, model) {
  const data = catalog?.data;
  if (!data || data.id !== model || !Array.isArray(data.endpoints)) return false;
  return data.endpoints.some((endpoint) => isWithinPriceCaps(endpoint?.pricing) && Array.isArray(endpoint.supported_parameters) && endpoint.supported_parameters.includes('structured_outputs'));
}

function tokenCount(value) {
  return Number.isInteger(value) && value >= 0 ? value : null;
}

function promptTokenBound(body, limits) {
  return new TextEncoder().encode(body).byteLength + limits.promptTokenMargin;
}

export function chargedCost(usage, promptBound, limits = providerLimits) {
  if (typeof usage?.cost === 'number' && Number.isFinite(usage.cost) && usage.cost >= 0) return usage.cost;
  const prompt = tokenCount(usage?.prompt_tokens) ?? promptBound;
  const completion = tokenCount(usage?.completion_tokens) ?? limits.maxTokens;
  return prompt * maxPricePerToken.prompt + completion * maxPricePerToken.completion;
}

async function boundedJson(response, maxBytes, failure) {
  if (!response.body) throw failure();
  const declared = Number(response.headers.get('content-length'));
  if (Number.isFinite(declared) && declared > maxBytes) {
    await response.body.cancel().catch(() => {});
    throw failure();
  }
  const reader = response.body.getReader();
  const chunks = [];
  let size = 0;
  while (true) {
    const { done, value } = await reader.read();
    if (done) break;
    size += value.byteLength;
    if (size > maxBytes) {
      await reader.cancel().catch(() => {});
      throw failure();
    }
    chunks.push(value);
  }
  const joined = new Uint8Array(size);
  let offset = 0;
  for (const chunk of chunks) {
    joined.set(chunk, offset);
    offset += chunk.byteLength;
  }
  try {
    return JSON.parse(new TextDecoder('utf-8', { fatal: true }).decode(joined));
  } catch {
    throw failure();
  }
}

function headerValue(headers, name) {
  if (!headers) return null;
  if (typeof headers.get === 'function') return headers.get(name);
  if (typeof headers !== 'object') return null;
  const key = Object.keys(headers).find((item) => item.toLowerCase() === name);
  return key === undefined ? null : String(headers[key]);
}

export function retryAfterSeconds(sources, nowMs) {
  for (const headers of sources) {
    const retryAfter = headerValue(headers, 'retry-after');
    if (retryAfter !== null && retryAfter.trim() !== '') {
      const seconds = /^\d+$/.test(retryAfter.trim()) ? Number(retryAfter.trim()) : Math.ceil((Date.parse(retryAfter) - nowMs) / 1000);
      if (Number.isFinite(seconds)) return Math.min(Math.max(seconds, 1), 86400);
    }
    const reset = Number(headerValue(headers, 'x-ratelimit-reset'));
    if (Number.isFinite(reset) && reset > 0) {
      const resetMs = reset < 1e12 ? reset * 1000 : reset;
      return Math.min(Math.max(Math.ceil((resetMs - nowMs) / 1000), 1), 86400);
    }
  }
  return undefined;
}

export function classifyRateLimit(errorBody) {
  const description = JSON.stringify(errorBody?.error ?? {}).toLowerCase();
  if (description.includes('free-models-per-day')) return { code: 'quota_exhausted', status: 429 };
  return { code: 'provider_busy', status: 503 };
}

function upstreamFailure(status) {
  if (status === 402) return new AssessmentError('quota_exhausted', 429);
  if (status === 404) return new AssessmentError('model_unavailable', 503);
  return new AssessmentError('provider_unavailable', 503);
}

function withRetry(error, retryAfter) {
  if (retryAfter !== undefined) error.retryAfter = retryAfter;
  return error;
}

function deadline(signal, ms) {
  const timeout = AbortSignal.timeout(ms);
  return signal ? AbortSignal.any([signal, timeout]) : timeout;
}

export function createAssessor({ apiKey, model = allowedModels[0], fetcher = fetch, now = Date.now, trace, limits = providerLimits }) {
  if (typeof apiKey !== 'string' || !apiKey) throw new AssessmentError('service_not_configured', 503);
  if (!allowedModels.includes(model)) throw new AssessmentError('model_not_allowed', 503);
  let catalogValidUntil = 0;

  async function verifyModel(signal) {
    if (catalogValidUntil > now()) return;
    let response;
    try {
      response = await fetcher(`${openRouterBase}/models/${model}/endpoints`, { headers: { accept: 'application/json' }, signal: deadline(signal, limits.catalogTimeoutMs) });
    } catch {
      throw new AssessmentError('catalog_unavailable', 503);
    }
    if (response.status === 404) throw new AssessmentError('model_unavailable', 503);
    if (!response.ok) throw new AssessmentError('catalog_unavailable', 503);
    const catalog = await boundedJson(response, limits.catalogMaxBytes, () => new AssessmentError('catalog_unavailable', 503));
    if (!pricedRoute(catalog, model)) throw new AssessmentError('model_unavailable', 503);
    catalogValidUntil = now() + limits.catalogTtlMs;
  }

  return async function assess(rawInput, { signal, onInference } = {}) {
    const input = validateInput(rawInput);
    const { prefix } = unitScheme(input);
    let cost = 0;
    try {
      await verifyModel(signal);
      const body = JSON.stringify({
        model,
        messages: [{ role: 'system', content: systemPromptFor(input.language, input.audience) }, { role: 'user', content: JSON.stringify(learnerRecord(input, prefix)) }],
        max_tokens: limits.maxTokens,
        temperature: 0.2,
        reasoning: { enabled: false },
        response_format: { type: 'json_schema', json_schema: { name: 'vuse_assessment', strict: true, schema: assessmentSchema(input.source, prefix) } },
        provider: { max_price: { prompt: maxPricePerMillion.prompt, completion: maxPricePerMillion.completion, request: 0, image: 0 }, require_parameters: true, allow_fallbacks: true },
      });
      const promptBound = promptTokenBound(body, limits);
      if (onInference) onInference();
      cost = chargedCost(undefined, promptBound, limits);
      let response;
      try {
        response = await fetcher(`${openRouterBase}/chat/completions`, {
          method: 'POST',
          headers: { 'content-type': 'application/json', authorization: `Bearer ${apiKey}`, 'X-Title': 'vuse' },
          signal: deadline(signal, limits.completionTimeoutMs),
          body,
        });
      } catch {
        throw new AssessmentError('provider_unavailable', 503);
      }
      if (response.status === 429) {
        cost = 0;
        const errorBody = await boundedJson(response, limits.errorMaxBytes, () => new AssessmentError('provider_busy', 503)).catch(() => null);
        const { code, status } = classifyRateLimit(errorBody);
        throw withRetry(new AssessmentError(code, status), retryAfterSeconds([response.headers, errorBody?.error?.metadata?.headers], now()));
      }
      if (!response.ok) {
        cost = 0;
        await response.body?.cancel().catch(() => {});
        if (response.status === 404) catalogValidUntil = 0;
        throw withRetry(upstreamFailure(response.status), retryAfterSeconds([response.headers], now()));
      }
      const result = await boundedJson(response, limits.completionMaxBytes, () => new AssessmentError('provider_incomplete'));
      cost = chargedCost(result?.usage, promptBound, limits);
      const choice = Array.isArray(result?.choices) ? result.choices[0] : undefined;
      if (trace) trace({ finishReason: choice?.finish_reason, content: choice?.message?.content, usage: result?.usage });
      if (result?.error || choice?.finish_reason !== 'stop') throw new AssessmentError('provider_incomplete');
      const assessment = parseAssessment(choice?.message?.content, input);
      return { assessment, model, groundedIn: 'provided_source', actualCost: cost };
    } catch (error) {
      const failure = error instanceof AssessmentError ? error : new AssessmentError('provider_unavailable', 503);
      if (cost > 0) failure.cost = cost;
      throw failure;
    }
  };
}
