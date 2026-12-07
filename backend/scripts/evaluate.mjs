import { mkdir, writeFile } from 'node:fs/promises';
import { parseArgs } from 'node:util';
import { readProviderKey } from '../src/external-env.mjs';
import { allowedModels, createAssessor, isWithinPriceCaps, maxPricePerMillion, openRouterBase, pricedRoute } from '../src/provider.mjs';
import { cases, gradeCase } from './eval-cases.mjs';

export const liveCallCeiling = 60;
export const sampleCeiling = 5;
export const stopCodes = Object.freeze(['quota_exhausted', 'provider_busy', 'model_unavailable', 'catalog_unavailable', 'service_not_configured']);

function costOf(value) {
  return typeof value === 'number' && Number.isFinite(value) && value >= 0 ? value : 0;
}

export function selectCases(caseOption) {
  if (!caseOption) return [...cases];
  const ids = caseOption.split(',').map((value) => value.trim()).filter(Boolean);
  const unknown = ids.filter((id) => !cases.some((item) => item.id === id));
  if (unknown.length) throw new Error(`unknown_case:${unknown.join(',')}`);
  return cases.filter((item) => ids.includes(item.id));
}

export async function runEvaluation({ selected, assess, maxCalls, now = Date.now, log = () => {} }) {
  const results = [];
  let calls = 0;
  let stopped = null;
  let totalCost = 0;
  for (const item of selected) {
    if (stopped) {
      results.push({ id: item.id, status: 'not_run', reason: `stopped_after_${stopped}` });
      continue;
    }
    if (calls >= maxCalls) {
      results.push({ id: item.id, status: 'not_run', reason: 'live_call_budget' });
      continue;
    }
    const started = now();
    calls += 1;
    try {
      const result = await assess(item.input);
      const grade = gradeCase(item, result.assessment);
      const actualCost = costOf(result.actualCost);
      totalCost += actualCost;
      const entry = { id: item.id, status: grade.passed ? 'passed' : 'failed', failures: grade.failures, elapsedMs: now() - started, kinds: result.assessment.findings.map((finding) => finding.kind), actualCost, model: result.model, assessment: result.assessment };
      results.push(entry);
      log({ case: item.id, status: entry.status, kinds: entry.kinds, failures: entry.failures, elapsedMs: entry.elapsedMs, actualCost });
    } catch (error) {
      const code = error.code ?? 'request_failed';
      const actualCost = costOf(error.cost);
      totalCost += actualCost;
      results.push({ id: item.id, status: 'error', code, elapsedMs: now() - started, actualCost });
      log({ case: item.id, status: 'error', code, elapsedMs: now() - started, actualCost });
      if (stopCodes.includes(code)) stopped = code;
    }
  }
  return { calls, stopped, totalCost, results };
}

async function main() {
  const { values } = parseArgs({ options: { case: { type: 'string' }, model: { type: 'string' }, 'max-calls': { type: 'string' }, samples: { type: 'string' }, 'dry-run': { type: 'boolean' } } });
  const model = values.model ?? allowedModels[0];
  if (!allowedModels.includes(model)) throw new Error('model_not_allowed');
  const maxCalls = Math.min(Number(values['max-calls'] ?? liveCallCeiling), liveCallCeiling);
  if (!Number.isInteger(maxCalls) || maxCalls < 1) throw new Error('invalid_max_calls');
  const samples = Number(values.samples ?? 1);
  if (!Number.isInteger(samples) || samples < 1 || samples > sampleCeiling) throw new Error('invalid_samples');
  const selected = Array.from({ length: samples }, () => selectCases(values.case)).flat();
  if (values['dry-run']) {
    console.log(JSON.stringify({ model, maxCalls, cases: selected.map((item) => ({ id: item.id, domain: item.domain, covers: item.covers })) }, null, 2));
    return 0;
  }
  const apiKey = readProviderKey();
  const catalogResponse = await fetch(`${openRouterBase}/models/${model}/endpoints`, { signal: AbortSignal.timeout(10000) });
  const catalog = catalogResponse.ok ? await catalogResponse.json() : null;
  const route = pricedRoute(catalog, model);
  const pricing = { model, httpStatus: catalogResponse.status, maxPricePerMillion, endpoints: catalog?.data?.endpoints?.map((endpoint) => ({ provider: endpoint.provider_name, prompt: endpoint.pricing?.prompt, completion: endpoint.pricing?.completion, request: endpoint.pricing?.request ?? null, structuredOutputs: endpoint.supported_parameters?.includes('structured_outputs') ?? false, withinCaps: isWithinPriceCaps(endpoint.pricing) })) ?? [], routable: route };
  console.log(JSON.stringify({ pricing }));
  if (!route) {
    console.log(JSON.stringify({ stopped: 'model_unavailable' }));
    return 1;
  }
  const traces = [];
  const assess = createAssessor({ apiKey, model, trace: (value) => traces.push(value) });
  const startedAt = new Date().toISOString();
  const run = await runEvaluation({ selected, assess, maxCalls, log: (entry) => console.log(JSON.stringify(entry)) });
  const report = { at: startedAt, model, pricing, maxCalls, calls: run.calls, stopped: run.stopped, totalCost: run.totalCost, scope: 'Synthetic Go, simple physics and learning-science cases. Rule-based grading of finding kinds, quoted claims and evidence provenance plus manual semantic review; not a general tutor-quality certification.', results: run.results };
  const outDir = new URL('../../.local/', import.meta.url);
  await mkdir(outDir, { recursive: true });
  const history = new URL('evaluations/', outDir);
  await mkdir(history, { recursive: true });
  const runId = startedAt.replaceAll(':', '-');
  await writeFile(new URL(runId + '.json', history), JSON.stringify(report, null, 2));
  await writeFile(new URL(runId + '-traces.json', history), JSON.stringify(traces, null, 2));
  await writeFile(new URL('ai-evaluation.json', outDir), JSON.stringify(report, null, 2));
  await writeFile(new URL('ai-synthetic-traces.json', outDir), JSON.stringify(traces, null, 2));
  const passed = run.results.filter((item) => item.status === 'passed').length;
  const byCase = {};
  for (const item of run.results) {
    byCase[item.id] ??= { passed: 0, failed: 0, error: 0, not_run: 0 };
    byCase[item.id][item.status] += 1;
  }
  console.log(JSON.stringify({ summary: { selected: selected.length, samples, calls: run.calls, passed, stopped: run.stopped, totalCost: run.totalCost, byCase } }));
  return passed === selected.length ? 0 : 1;
}

if (import.meta.main) process.exitCode = await main();
