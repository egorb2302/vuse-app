import test from 'node:test';
import assert from 'node:assert/strict';
import { sourceUnits } from '../src/assessment.mjs';
import { allowedModels, chargedCost, classifyRateLimit, createAssessor, isWithinPriceCaps, maxPricePerMillion, maxPricePerToken, openRouterBase, pricedRoute, providerLimits, retryAfterSeconds } from '../src/provider.mjs';

const model = allowedModels[0];
const input = { goal: 'Explain nil', source: 'A nil error means no error was returned by the function.', answer: 'nil means no error.' };
const capped = { prompt: '0.00000008', completion: '0.00000030', request: '0', image: '0', discount: 0 };
const catalog = (pricing = capped, extra = {}) => ({ data: { id: model, endpoints: [{ provider_name: 'Test', pricing, supported_parameters: ['response_format', 'structured_outputs'], ...extra }] } });
const content = JSON.stringify({ summary: 'Matches.', findings: [{ kind: 'correct', answerQuote: 'nil means no error.', explanation: 'Matches the source.', evidenceId: 'vuse-source-1' }], followUp: { question: 'What if it is not nil?', purpose: 'Checks the other branch.' } });
const completion = (overrides = {}) => ({ choices: [{ finish_reason: 'stop', message: { content } }], usage: { prompt_tokens: 700, completion_tokens: 120, cost: 0.00008 }, ...overrides });
const near = (actual, expected) => assert.ok(Math.abs(actual - expected) < 1e-12, `${actual} != ${expected}`);
const bytes = (text) => new TextEncoder().encode(text).byteLength;
const atCaps = (promptTokens, completionTokens = providerLimits.maxTokens) => promptTokens * 0.10e-6 + completionTokens * 0.35e-6;
const sentBound = (call, completionTokens) => atCaps(bytes(call.options.body) + providerLimits.promptTokenMargin, completionTokens);
const oldFixedWorstCase = atCaps(12000);

function fakeFetch(handlers) {
  const calls = [];
  const fetcher = async (url, options = {}) => {
    calls.push({ url, options });
    const handler = url.endsWith('/endpoints') ? handlers.catalog : handlers.completion;
    return typeof handler === 'function' ? handler(url, options) : handler;
  };
  return { calls, fetcher };
}

test('price caps: token prices up to the cap pass, anything above, any non-token fee or a malformed price fails', () => {
  assert.equal(model, 'google/gemma-4-26b-a4b-it');
  near(maxPricePerToken.prompt * 1e6, maxPricePerMillion.prompt);
  near(maxPricePerToken.completion * 1e6, maxPricePerMillion.completion);
  assert.equal(isWithinPriceCaps(capped), true);
  assert.equal(isWithinPriceCaps({ prompt: '0.0000001', completion: '0.00000035' }), true, 'exactly at the caps');
  assert.equal(isWithinPriceCaps({ prompt: 0, completion: '0', request: null, web_search: undefined, discount: 0.5 }), true);
  assert.equal(isWithinPriceCaps({ prompt: '0.00000005', completion: '0.0000002', internal_reasoning: '0.0000002', input_cache_read: '0.00000001', input_cache_write: '0.0000001' }), true);
  for (const pricing of [
    undefined, null, {}, [], { prompt: '0.00000005' },
    { prompt: '0.00000011', completion: '0.0000003' },
    { prompt: '0.00000005', completion: '0.00000036' },
    { prompt: '0.00000005', completion: '0.0000003', internal_reasoning: '0.000001' },
    { prompt: '0.00000005', completion: '0.0000003', input_cache_write: '0.0000002' },
    { prompt: '0.00000005', completion: '0.0000003', request: '0.0001' },
    { prompt: '0.00000005', completion: '0.0000003', image: '0.001' },
    { prompt: '0.00000005', completion: '0.0000003', web_search: '0.004' },
    { prompt: '0.00000005', completion: '0.0000003', audio: '0.00001' },
    { prompt: '0.00000005', completion: '0.0000003', request: ' ' },
    { prompt: 'NaN', completion: '0' }, { prompt: '', completion: '0' }, { prompt: '-0.00000001', completion: '0' }, { prompt: '-1', completion: '-1' },
    { prompt: ' ', completion: '0' }, { prompt: false, completion: '0' }, { prompt: ['0'], completion: '0' }, { prompt: '0x0', completion: '0' },
    { prompt: Infinity, completion: '0' }, { prompt: -0.00000001, completion: '0' },
  ]) {
    assert.equal(isWithinPriceCaps(pricing), false, JSON.stringify(pricing));
  }
});

test('a priced route needs the exact model id and at least one capped endpoint with structured outputs', () => {
  assert.equal(pricedRoute(catalog(), model), true);
  assert.equal(pricedRoute(catalog(), 'google/gemma-4-31b-it'), false);
  assert.equal(pricedRoute({ data: { id: model, endpoints: [] } }, model), false, 'empty endpoints');
  assert.equal(pricedRoute(catalog({ prompt: '0.0000002', completion: '0.0000003' }), model), false, 'over the cap');
  assert.equal(pricedRoute(catalog({ ...capped, request: '0.0002' }), model), false, 'per-request fee');
  assert.equal(pricedRoute(catalog(undefined, { supported_parameters: ['response_format'] }), model), false, 'no structured outputs');
  assert.equal(pricedRoute(catalog(undefined, { supported_parameters: undefined }), model), false);
  const mixed = catalog({ prompt: '0.000001', completion: '0.000002' });
  mixed.data.endpoints.push({ provider_name: 'Cheap', pricing: capped, supported_parameters: ['structured_outputs'] });
  assert.equal(pricedRoute(mixed, model), true, 'one capped endpoint is enough: max_price keeps routing below the caps');
  const split = catalog();
  split.data.endpoints = [{ pricing: capped, supported_parameters: ['response_format'] }, { pricing: { prompt: '0.000001', completion: '0' }, supported_parameters: ['structured_outputs'] }];
  assert.equal(pricedRoute(split, model), false, 'caps and structured outputs must hold on the same endpoint');
  assert.equal(pricedRoute(null, model), false);
});

test('cost accounting: reported cost first, then a token bound at the caps, then the prompt bound of the request itself', () => {
  const bound = 5000;
  assert.equal(chargedCost({ cost: 0.00008, prompt_tokens: 700, completion_tokens: 120 }, bound), 0.00008);
  assert.equal(chargedCost({ cost: 0 }, bound), 0);
  near(chargedCost({ prompt_tokens: 1000, completion_tokens: 200 }, bound), 1000 * 0.10e-6 + 200 * 0.35e-6);
  near(chargedCost({ cost: null, prompt_tokens: 1000, completion_tokens: 200 }, bound), 1000 * 0.10e-6 + 200 * 0.35e-6);
  near(chargedCost({ cost: '0.00008', prompt_tokens: 10, completion_tokens: 10 }, bound), 10 * 0.10e-6 + 10 * 0.35e-6);
  near(chargedCost({ cost: -1, prompt_tokens: 10, completion_tokens: 10 }, bound), 10 * 0.10e-6 + 10 * 0.35e-6);
  near(chargedCost({ prompt_tokens: 1000 }, bound), 1000 * 0.10e-6 + providerLimits.maxTokens * 0.35e-6);
  near(chargedCost({ completion_tokens: 200 }, bound), bound * 0.10e-6 + 200 * 0.35e-6);
  near(chargedCost(undefined, bound), atCaps(bound));
  near(chargedCost({}, bound), atCaps(bound));
  near(chargedCost({ cost: Number.NaN, prompt_tokens: 1.5, completion_tokens: -3 }, bound), atCaps(bound));
  near(chargedCost(undefined, 40000), atCaps(40000));
});

const cjkInput = { goal: '解释'.repeat(400), source: '这是一个关于错误值的句子。'.repeat(923), answer: '错误'.repeat(3000) };
const manyUnitInput = { goal: 'Explain a.', source: 'a. '.repeat(4000).trim(), answer: 'a.' };

test('without reported usage a check is charged from the bytes it sent, never below one prompt token per byte', async () => {
  assert.equal(cjkInput.source.length, 11999);
  assert.equal(sourceUnits(manyUnitInput.source).length, 4000);
  for (const [name, data] of [['cjk', cjkInput], ['many units', manyUnitInput], ['small', input]]) {
    for (const [scenario, handler, completionTokens] of [
      ['network failure after send', () => { throw new TypeError('fetch failed'); }, undefined],
      ['unreadable body', () => new Response('<html>busy</html>'), undefined],
      ['usage without prompt tokens', () => Response.json(completion({ usage: { completion_tokens: 120 } })), 120],
      ['no usage at all', () => Response.json(completion({ usage: undefined })), undefined],
    ]) {
      const { calls, fetcher } = fakeFetch({ catalog: () => Response.json(catalog()), completion: handler });
      const outcome = await createAssessor({ apiKey: 'test', fetcher })(data).then((value) => value.actualCost, (error) => error.cost);
      const sent = calls[1].options.body;
      assert.ok(outcome >= atCaps(bytes(sent), completionTokens), `${name} / ${scenario}: ${outcome} is below ${bytes(sent)} prompt tokens at the cap`);
      near(outcome, sentBound(calls[1], completionTokens));
      if (name !== 'small') assert.ok(outcome > oldFixedWorstCase, `${name} / ${scenario} exceeds the old fixed 12,000-token bound`);
    }
  }
});

test('client-selected or unlisted models are refused before any network call', () => {
  assert.throws(() => createAssessor({ apiKey: 'test', model: 'openai/gpt-paid' }), { code: 'model_not_allowed' });
  assert.throws(() => createAssessor({ apiKey: 'test', model: 'google/gemma-4-26b-a4b-it:free' }), { code: 'model_not_allowed' });
  assert.throws(() => createAssessor({ apiKey: '' }), { code: 'service_not_configured' });
});

test('catalog price change stops inference before credentials are sent', async () => {
  for (const pricing of [{ prompt: '0.0000002', completion: '0.0000003' }, { ...capped, request: '0.001' }]) {
    const { calls, fetcher } = fakeFetch({ catalog: () => Response.json(catalog(pricing)) });
    let inference = false;
    const assess = createAssessor({ apiKey: 'secret-key', fetcher });
    const error = await assess(input, { onInference: () => { inference = true; } }).then(() => null, (value) => value);
    assert.equal(error.code, 'model_unavailable');
    assert.equal(error.status, 503);
    assert.equal(error.cost, undefined, 'nothing billed');
    assert.equal(calls.length, 1);
    assert.equal(calls[0].url, `${openRouterBase}/models/${model}/endpoints`);
    assert.equal(JSON.stringify(calls[0].options).includes('secret-key'), false);
    assert.equal(inference, false);
  }
});

test('catalog failures are reported as catalog_unavailable, a missing or unroutable model as model_unavailable', async () => {
  for (const [handler, code] of [
    [() => { throw new TypeError('network'); }, 'catalog_unavailable'],
    [() => new Response('oops', { status: 500 }), 'catalog_unavailable'],
    [() => new Response('{not json', { status: 200 }), 'catalog_unavailable'],
    [() => new Response('x'.repeat(70000), { status: 200 }), 'catalog_unavailable'],
    [() => new Response('{}', { status: 404 }), 'model_unavailable'],
    [() => Response.json({ data: { id: 'other/model', endpoints: [] } }), 'model_unavailable'],
    [() => Response.json({ data: { id: model, endpoints: [] } }), 'model_unavailable'],
    [() => Response.json(catalog(undefined, { supported_parameters: ['response_format'] })), 'model_unavailable'],
  ]) {
    const assess = createAssessor({ apiKey: 'test', fetcher: fakeFetch({ catalog: handler }).fetcher });
    await assert.rejects(assess(input), { code, status: 503 });
  }
});

test('sends the pinned model under the price caps, with same-model fallbacks, and keeps learner data in a separate data message', async () => {
  const { calls, fetcher } = fakeFetch({ catalog: () => Response.json(catalog()), completion: () => Response.json(completion()) });
  let inference = 0;
  const result = await createAssessor({ apiKey: 'test', fetcher })(input, { onInference: () => { inference += 1; } });
  assert.equal(inference, 1);
  assert.deepEqual(result, { assessment: { summary: 'Matches.', findings: [{ kind: 'correct', answerQuote: 'nil means no error.', explanation: 'Matches the source.', evidenceQuote: input.source }], followUp: { question: 'What if it is not nil?', purpose: 'Checks the other branch.' } }, model, groundedIn: 'provided_source', actualCost: 0.00008 });
  assert.equal(calls[1].url, `${openRouterBase}/chat/completions`);
  const body = JSON.parse(calls[1].options.body);
  assert.equal(body.model, model);
  assert.equal(body.models, undefined);
  assert.deepEqual(body.provider, { max_price: { prompt: 0.10, completion: 0.35, request: 0, image: 0 }, require_parameters: true, allow_fallbacks: true });
  for (const fee of ['request', 'image']) assert.equal(isWithinPriceCaps({ ...capped, [fee]: '0.0001' }), false, `the catalog rule and max_price both refuse a ${fee} fee`);
  assert.equal(body.temperature, 0.2);
  assert.equal(body.max_tokens, 1800);
  assert.deepEqual(body.reasoning, { enabled: false });
  assert.equal(body.response_format.type, 'json_schema');
  assert.equal(body.response_format.json_schema.strict, true);
  assert.equal(body.messages[0].role, 'system');
  assert.deepEqual(JSON.parse(body.messages[1].content), { goal: input.goal, sourceUnits: sourceUnits(input.source), answer: input.answer });
  assert.equal(calls[1].options.headers.authorization, 'Bearer test');
});

test('a requested feedback language reaches only the trusted system prompt', async () => {
  const { calls, fetcher } = fakeFetch({ catalog: () => Response.json(catalog()), completion: () => Response.json(completion()) });
  await createAssessor({ apiKey: 'test', fetcher })({ ...input, language: 'ru' });
  const body = JSON.parse(calls[1].options.body);
  assert.ok(body.messages[0].content.includes('in Russian only'));
  assert.ok(!body.messages[0].content.includes('Respond in English only'));
  assert.deepEqual(JSON.parse(body.messages[1].content), { goal: input.goal, sourceUnits: sourceUnits(input.source), answer: input.answer });
  const english = fakeFetch({ catalog: () => Response.json(catalog()), completion: () => Response.json(completion()) });
  await createAssessor({ apiKey: 'test', fetcher: english.fetcher })(input);
  assert.ok(JSON.parse(english.calls[1].options.body).messages[0].content.includes('Respond in English only'));
});

test('a beginner audience reaches only the trusted system prompt', async () => {
  const { calls, fetcher } = fakeFetch({ catalog: () => Response.json(catalog()), completion: () => Response.json(completion()) });
  await createAssessor({ apiKey: 'test', fetcher })({ ...input, language: 'ru', audience: 'beginner' });
  const body = JSON.parse(calls[1].options.body);
  assert.ok(body.messages[0].content.includes('chose to explain this for a beginner'));
  assert.ok(body.messages[0].content.includes('in Russian only'));
  assert.deepEqual(JSON.parse(body.messages[1].content), { goal: input.goal, sourceUnits: sourceUnits(input.source), answer: input.answer, wordsNotInSource: [] });
  const plain = fakeFetch({ catalog: () => Response.json(catalog()), completion: () => Response.json(completion()) });
  await createAssessor({ apiKey: 'test', fetcher: plain.fetcher })(input);
  assert.ok(!JSON.parse(plain.calls[1].options.body).messages[0].content.includes('for a beginner'));
  assert.deepEqual(JSON.parse(JSON.parse(plain.calls[1].options.body).messages[1].content), { goal: input.goal, sourceUnits: sourceUnits(input.source), answer: input.answer });
});

test('prompt units, schema enum and parser share a prefix that avoids identifiers in the material', async () => {
  const slices = { goal: 'Explain what append does to s1 here.', source: 's1 := []int{1, 2, 3}. s2 := s1[:2] shares the backing array with s1. Appending to s2 can overwrite s1[2].', answer: 'Appending to s2 changes s1 because they share memory.' };
  const reply = JSON.stringify({ summary: 'Right: s2 shares memory with s1.', findings: [{ kind: 'correct', answerQuote: 'Appending to s2 changes s1', explanation: 'Source unit vuse-source-2 states the sharing.', evidenceId: 'vuse-source-2' }], followUp: { question: 'How would you avoid it?', purpose: 'Checks copying.' } });
  const { calls, fetcher } = fakeFetch({ catalog: () => Response.json(catalog()), completion: () => Response.json(completion({ choices: [{ finish_reason: 'stop', message: { content: reply } }] })) });
  const result = await createAssessor({ apiKey: 'test', fetcher })(slices);
  const body = JSON.parse(calls[1].options.body);
  assert.deepEqual(JSON.parse(body.messages[1].content).sourceUnits.map((unit) => unit.id), ['vuse-source-1', 'vuse-source-2', 'vuse-source-3']);
  assert.deepEqual(body.response_format.json_schema.schema.properties.findings.items.properties.evidenceId.enum, ['vuse-source-1', 'vuse-source-2', 'vuse-source-3', null]);
  assert.equal(result.assessment.findings[0].evidenceQuote, 's2 := s1[:2] shares the backing array with s1.');
  assert.equal(result.assessment.findings[0].explanation, 'The source states the sharing.');
  assert.equal(result.assessment.summary, 'Right: s2 shares memory with s1.');
});

test('input label collisions use the same fresh namespace throughout a completion', async () => {
  const data = {
    goal: 'Explain the label VUSE-SOURCE-1-1.',
    source: 'The label vuse-source-1 names a document. That document contains hello.',
    answer: 'vuse-source-1 names a document.',
  };
  const reply = JSON.stringify({
    summary: 'vuse-source-1 names a document, as vuse-source-2-1 states.',
    findings: [{ kind: 'correct', answerQuote: data.answer, explanation: 'Matches vuse-source-2-1.', evidenceId: 'vuse-source-2-1' }],
    followUp: { question: 'What does the document vuse-source-1 contain?', purpose: 'Read the document.' },
  });
  const { calls, fetcher } = fakeFetch({ catalog: () => Response.json(catalog()), completion: () => Response.json(completion({ choices: [{ finish_reason: 'stop', message: { content: reply } }] })) });
  const result = await createAssessor({ apiKey: 'test', fetcher })(data);
  const body = JSON.parse(calls[1].options.body);
  const ids = JSON.parse(body.messages[1].content).sourceUnits.map((unit) => unit.id);
  assert.deepEqual(ids, ['vuse-source-2-1', 'vuse-source-2-2']);
  assert.deepEqual(body.response_format.json_schema.schema.properties.findings.items.properties.evidenceId.enum, [...ids, null]);
  assert.equal(result.assessment.summary, 'vuse-source-1 names a document, as the source states.');
  assert.equal(result.assessment.findings[0].answerQuote, data.answer);
  assert.equal(result.assessment.findings[0].evidenceQuote, 'The label vuse-source-1 names a document.');
  assert.equal(result.assessment.followUp.question, 'What does the document vuse-source-1 contain?');
});

test('catalog verification is cached and re-checked after its time to live', async () => {
  let clock = 1000;
  const { calls, fetcher } = fakeFetch({ catalog: () => Response.json(catalog()), completion: () => Response.json(completion()) });
  const assess = createAssessor({ apiKey: 'test', fetcher, now: () => clock });
  await assess(input);
  await assess(input);
  clock += 300001;
  await assess(input);
  assert.deepEqual(calls.map((call) => call.url.endsWith('/endpoints')), [true, false, false, true, false]);
});

test('upstream 429s are classified: daily free quota is quota_exhausted, saturation and per-minute limits are provider_busy', async () => {
  const daily = { error: { code: 429, message: 'Rate limit exceeded: free-models-per-day. Add 10 credits to unlock 1000 free model requests per day', metadata: { headers: { 'X-RateLimit-Limit': '50', 'X-RateLimit-Remaining': '0', 'X-RateLimit-Reset': '1762300800000' } } } };
  const perMinute = { error: { code: 429, message: 'Rate limit exceeded: free-models-per-min. ', metadata: { headers: { 'X-RateLimit-Limit': '20', 'X-RateLimit-Remaining': '0', 'X-RateLimit-Reset': '1762300030000' }, provider_name: null } } };
  const upstream = { error: { code: 429, message: 'Provider returned error', metadata: { raw: `${model} is temporarily rate-limited upstream. Please retry shortly.`, provider_name: 'Nvidia' } } };
  const now = () => 1762300000000;
  for (const [body, headers, code, status, retryAfter] of [
    [daily, {}, 'quota_exhausted', 429, 800],
    [perMinute, {}, 'provider_busy', 503, 30],
    [upstream, { 'retry-after': '7' }, 'provider_busy', 503, 7],
    [{}, {}, 'provider_busy', 503, undefined],
  ]) {
    const { calls, fetcher } = fakeFetch({ catalog: () => Response.json(catalog()), completion: () => Response.json(body, { status: 429, headers }) });
    const error = await createAssessor({ apiKey: 'test', fetcher, now })(input).then(() => null, (value) => value);
    assert.equal(error.code, code);
    assert.equal(error.status, status);
    assert.equal(error.retryAfter, retryAfter);
    assert.equal(calls.length, 2, 'no automatic retry');
    assert.equal(JSON.stringify(error).includes('rate-limited upstream'), false);
  }
  assert.deepEqual(classifyRateLimit(null), { code: 'provider_busy', status: 503 });
});

test('retry-after parsing accepts seconds, HTTP dates and epoch reset headers and clamps to a day', () => {
  const now = Date.parse('2026-11-04T12:00:00Z');
  assert.equal(retryAfterSeconds([new Headers({ 'retry-after': '12' })], now), 12);
  assert.equal(retryAfterSeconds([new Headers({ 'retry-after': 'Wed, 04 Nov 2026 12:01:00 GMT' })], now), 60);
  assert.equal(retryAfterSeconds([new Headers(), { 'X-RateLimit-Reset': String(now + 5000) }], now), 5);
  assert.equal(retryAfterSeconds([{ 'x-ratelimit-reset': String(Math.floor(now / 1000) + 9) }], now), 9);
  assert.equal(retryAfterSeconds([{ 'retry-after': '999999' }], now), 86400);
  assert.equal(retryAfterSeconds([{ 'retry-after': 'soon' }, undefined], now), undefined);
});

test('other upstream failures never fall back, are not billed and never forward raw provider text', async () => {
  for (const [status, code, mapped] of [[402, 'quota_exhausted', 429], [404, 'model_unavailable', 503], [400, 'provider_unavailable', 503], [401, 'provider_unavailable', 503], [403, 'provider_unavailable', 503], [408, 'provider_unavailable', 503], [500, 'provider_unavailable', 503], [502, 'provider_unavailable', 503], [503, 'provider_unavailable', 503]]) {
    const { calls, fetcher } = fakeFetch({ catalog: () => Response.json(catalog()), completion: () => Response.json({ error: { code: status, message: 'secret upstream detail sk-or-xyz' } }, { status }) });
    const error = await createAssessor({ apiKey: 'test', fetcher })(input).then(() => null, (value) => value);
    assert.equal(error.code, code, String(status));
    assert.equal(error.status, mapped);
    assert.equal(error.cost, undefined, String(status));
    assert.equal(error.message.includes('secret'), false);
    assert.equal(calls.length, 2);
  }
  const offline = fakeFetch({ catalog: () => Response.json(catalog()), completion: () => { throw new TypeError('fetch failed'); } });
  const lost = await createAssessor({ apiKey: 'test', fetcher: offline.fetcher })(input).then(() => null, (value) => value);
  assert.equal(lost.code, 'provider_unavailable');
  assert.equal(lost.status, 503);
  near(lost.cost, sentBound(offline.calls[1]));
});

test('credits exhausted (402) is quota_exhausted with any Retry-After, and a 404 at inference forces a fresh catalog check', async () => {
  const credits = fakeFetch({ catalog: () => Response.json(catalog()), completion: () => Response.json({ error: { code: 402, message: 'Insufficient credits', metadata: { limit_source: 'openrouter_in_flight_budget' } } }, { status: 402, headers: { 'retry-after': '20' } }) });
  const error = await createAssessor({ apiKey: 'test', fetcher: credits.fetcher })(input).then(() => null, (value) => value);
  assert.deepEqual([error.code, error.status, error.retryAfter], ['quota_exhausted', 429, 20]);
  const gone = fakeFetch({ catalog: () => Response.json(catalog()), completion: () => Response.json({ error: { code: 404, message: 'No endpoints found that satisfy the max price' } }, { status: 404 }) });
  const assess = createAssessor({ apiKey: 'test', fetcher: gone.fetcher });
  await assert.rejects(assess(input), { code: 'model_unavailable', status: 503 });
  await assert.rejects(assess(input), { code: 'model_unavailable' });
  assert.deepEqual(gone.calls.map((call) => call.url.endsWith('/endpoints')), [true, false, true, false]);
});

test('truncated, errored, oversized or malformed completions are never accepted as assessments', async () => {
  for (const [body, code] of [
    [completion({ choices: [{ finish_reason: 'length', message: { content } }] }), 'provider_incomplete'],
    [completion({ choices: [{ finish_reason: 'error', message: { content }, error: { code: 502 } }] }), 'provider_incomplete'],
    [{ error: { code: 502, message: 'mid-request failure' } }, 'provider_incomplete'],
    [completion({ choices: [] }), 'provider_incomplete'],
    [completion({ choices: [{ finish_reason: 'stop', message: { content: '{bad json' } }] }), 'invalid_assessment'],
    [completion({ choices: [{ finish_reason: 'stop', message: { content: content.replace('"vuse-source-1"', '"vuse-source-9"') } }] }), 'invalid_evidence'],
  ]) {
    const { fetcher } = fakeFetch({ catalog: () => Response.json(catalog()), completion: () => Response.json(body) });
    await assert.rejects(createAssessor({ apiKey: 'test', fetcher })(input), { code });
  }
  const huge = fakeFetch({ catalog: () => Response.json(catalog()), completion: () => new Response(`{"pad":"${'x'.repeat(120000)}"}`) });
  await assert.rejects(createAssessor({ apiKey: 'test', fetcher: huge.fetcher })(input), { code: 'provider_incomplete' });
  const notJson = fakeFetch({ catalog: () => Response.json(catalog()), completion: () => new Response('<html>busy</html>') });
  await assert.rejects(createAssessor({ apiKey: 'test', fetcher: notJson.fetcher })(input), { code: 'provider_incomplete' });
});

test('the assessor returns the cost it used: reported, bounded from tokens, or bounded from the request size', async () => {
  const run = async (body) => {
    const { calls, fetcher } = fakeFetch({ catalog: () => Response.json(catalog()), completion: () => Response.json(body) });
    return { result: await createAssessor({ apiKey: 'test', fetcher })(input), calls };
  };
  assert.equal((await run(completion({ usage: { cost: 0.0004 } }))).result.actualCost, 0.0004, 'a nonzero reported cost is accepted');
  near((await run(completion({ usage: { prompt_tokens: 900, completion_tokens: 150 } }))).result.actualCost, 900 * 0.10e-6 + 150 * 0.35e-6);
  const unreported = await run(completion({ usage: undefined }));
  near(unreported.result.actualCost, sentBound(unreported.calls[1]));
});

test('a billed completion that fails parsing or validation still reports its cost', async () => {
  for (const [body, code, cost] of [
    [completion({ choices: [{ finish_reason: 'stop', message: { content: '{bad json' } }] }), 'invalid_assessment', 0.00008],
    [completion({ choices: [{ finish_reason: 'stop', message: { content: content.replace('"vuse-source-1"', '"vuse-source-9"') } }] }), 'invalid_evidence', 0.00008],
    [completion({ choices: [{ finish_reason: 'length', message: { content } }], usage: { prompt_tokens: 800, completion_tokens: 1800 } }), 'provider_incomplete', 800 * 0.10e-6 + 1800 * 0.35e-6],
    [{ error: { code: 502, message: 'mid-request failure' } }, 'provider_incomplete', null],
  ]) {
    const { calls, fetcher } = fakeFetch({ catalog: () => Response.json(catalog()), completion: () => Response.json(body) });
    const error = await createAssessor({ apiKey: 'test', fetcher })(input).then(() => null, (value) => value);
    assert.equal(error.code, code);
    near(error.cost, cost ?? sentBound(calls[1]));
  }
  const notJson = fakeFetch({ catalog: () => Response.json(catalog()), completion: () => new Response('<html>busy</html>') });
  const unreadable = await createAssessor({ apiKey: 'test', fetcher: notJson.fetcher })(input).then(() => null, (value) => value);
  assert.equal(unreadable.code, 'provider_incomplete');
  near(unreadable.cost, sentBound(notJson.calls[1]));
  const busy = fakeFetch({ catalog: () => Response.json(catalog()), completion: () => Response.json({ error: { code: 429 } }, { status: 429 }) });
  assert.equal((await createAssessor({ apiKey: 'test', fetcher: busy.fetcher })(input).then(() => null, (value) => value)).cost, undefined, 'a refused request is not billed');
});

test('the caller deadline aborts a stalled upstream body', async () => {
  const stalled = fakeFetch({
    catalog: () => Response.json(catalog()),
    completion: (url, options) => new Response(new ReadableStream({
      start(controller) {
        controller.enqueue(new TextEncoder().encode('{"choices":'));
        options.signal.addEventListener('abort', () => controller.error(options.signal.reason));
      },
    })),
  });
  const started = Date.now();
  const error = await createAssessor({ apiKey: 'test', fetcher: stalled.fetcher })(input, { signal: AbortSignal.timeout(200) }).then(() => null, (value) => value);
  assert.equal(error.code, 'provider_unavailable');
  near(error.cost, sentBound(stalled.calls[1]));
  assert.ok(Date.now() - started < 3000);
});
