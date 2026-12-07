import { mkdir, writeFile } from 'node:fs/promises';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const out = join(root, 'assets', 'catalog', 'wikipedia.json');
const agent = 'vuse-catalog-build/0.13 (Wikipedia vital articles level 3 index)';
const languages = ['en', 'ru', 'es', 'pt', 'fr', 'de', 'zh', 'ja', 'hi', 'ar'];
const sections = new Map([
  ['People', 'people'],
  ['History', 'history'],
  ['Geography', 'geography'],
  ['Arts', 'arts'],
  ['Everyday life', 'life'],
  ['Philosophy and religion', 'philosophy'],
  ['Society and social sciences', 'society'],
  ['Health, medicine and disease', 'health'],
  ['Science', 'science'],
  ['Technology', 'technology'],
  ['Mathematics', 'mathematics'],
]);

async function getJson(url) {
  for (let attempt = 1; ; attempt++) {
    await new Promise((resolve) => setTimeout(resolve, 1500));
    const response = await fetch(url, { headers: { 'user-agent': agent } });
    if (response.ok) return response.json();
    if (attempt >= 8) throw new Error(`${response.status} ${url}`);
    const wait = Number(response.headers.get('retry-after')) || 10 * attempt;
    await new Promise((resolve) => setTimeout(resolve, wait * 1000));
  }
}

function parse(wikitext) {
  const items = [];
  let category = null;
  for (const line of wikitext.split('\n')) {
    const heading = /^==([^=].*?)==\s*$/.exec(line);
    if (heading) {
      category = sections.get(heading[1].trim()) ?? null;
      continue;
    }
    if (!category || !line.startsWith('*')) continue;
    const link = /\[\[([^\]|#]+)(?:\|[^\]]*)?\]\]/.exec(line);
    if (link) items.push({ category, title: link[1].trim().replaceAll('_', ' ') });
  }
  return items;
}

function chunks(list, size) {
  const result = [];
  for (let i = 0; i < list.length; i += size) result.push(list.slice(i, i + size));
  return result;
}

const page = await getJson(
  'https://en.wikipedia.org/w/api.php?action=parse&page=Wikipedia:Vital_articles/Level_3&prop=wikitext&format=json&formatversion=2',
);
const items = parse(page.parse.wikitext);
const qids = new Map();
for (const batch of chunks(items.map((item) => item.title), 50)) {
  const params = new URLSearchParams({
    action: 'query',
    prop: 'pageprops',
    ppprop: 'wikibase_item',
    redirects: '1',
    format: 'json',
    formatversion: '2',
    titles: batch.join('|'),
  });
  const data = await getJson(`https://en.wikipedia.org/w/api.php?${params}`);
  const target = new Map(batch.map((title) => [title, title]));
  for (const step of [...(data.query.normalized ?? []), ...(data.query.redirects ?? [])]) {
    for (const [from, to] of target) if (to === step.from) target.set(from, step.to);
  }
  const byTitle = new Map(data.query.pages.map((p) => [p.title, p.pageprops?.wikibase_item]));
  for (const [from, to] of target) {
    const qid = byTitle.get(to);
    if (qid) qids.set(from, qid);
  }
}

const links = new Map();
for (const batch of chunks([...new Set(qids.values())], 50)) {
  const params = new URLSearchParams({
    action: 'wbgetentities',
    props: 'sitelinks',
    sitefilter: languages.map((l) => `${l}wiki`).join('|'),
    format: 'json',
    ids: batch.join('|'),
  });
  const data = await getJson(`https://www.wikidata.org/w/api.php?${params}`);
  for (const [id, entity] of Object.entries(data.entities)) {
    const titles = {};
    for (const language of languages) {
      const title = entity.sitelinks?.[`${language}wiki`]?.title;
      if (title) titles[language] = title;
    }
    links.set(id, titles);
  }
}

const seen = new Set();
const topics = [];
for (const item of items) {
  const qid = qids.get(item.title);
  if (!qid || seen.has(qid)) continue;
  const titles = links.get(qid);
  if (!titles?.en) continue;
  seen.add(qid);
  topics.push({ id: qid, c: item.category, t: titles });
}

await mkdir(dirname(out), { recursive: true });
await writeFile(
  out,
  `${JSON.stringify({ source: 'Wikipedia:Vital articles/Level 3', languages, topics })}\n`,
);
const counts = Object.fromEntries(
  languages.map((l) => [l, topics.filter((t) => t.t[l]).length]),
);
console.log(JSON.stringify({ parsed: items.length, topics: topics.length, counts }));
