export default {
  async fetch(request, env) {
    if (!env.API || typeof env.API.fetch !== 'function') {
      return new Response(JSON.stringify({ error: { code: 'service_not_configured' } }), {
        status: 503,
        headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store', 'x-content-type-options': 'nosniff' },
      });
    }
    return env.API.fetch(request);
  },
};
