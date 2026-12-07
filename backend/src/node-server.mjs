import { createServer } from 'node:http';

export const nodeServerLimits = Object.freeze({ headersTimeoutMs: 10000, requestTimeoutMs: 15000, keepAliveTimeoutMs: 5000, lingerMs: 2000 });

function bodyStream(incoming) {
  let iterator;
  return new ReadableStream({
    async pull(controller) {
      iterator ??= incoming.iterator({ destroyOnReturn: false });
      const { done, value } = await iterator.next();
      if (done) controller.close();
      else controller.enqueue(new Uint8Array(value.buffer, value.byteOffset, value.byteLength));
    },
    cancel() {
      iterator?.return().catch(() => {});
    },
  }, { highWaterMark: 0 });
}

function toRequest(incoming) {
  const headers = new Headers();
  for (let index = 0; index < incoming.rawHeaders.length; index += 2) headers.append(incoming.rawHeaders[index], incoming.rawHeaders[index + 1]);
  const hasBody = incoming.method !== 'GET' && incoming.method !== 'HEAD';
  return new Request(new URL(incoming.url ?? '/', 'http://127.0.0.1'), {
    method: incoming.method,
    headers,
    body: hasBody ? bodyStream(incoming) : undefined,
    duplex: hasBody ? 'half' : undefined,
  });
}

function lingerThenClose(incoming, socket, lingerMs) {
  const close = () => {
    clearTimeout(timer);
    socket.destroy();
  };
  const timer = setTimeout(close, lingerMs);
  incoming.once('end', close);
  incoming.once('error', close);
  incoming.resume();
}

export function createNodeServer(handle, overrides) {
  const limits = { ...nodeServerLimits, ...overrides };
  const server = createServer(async (incoming, outgoing) => {
    const socket = incoming.socket;
    outgoing.on('error', () => {});
    let response;
    try {
      response = await handle(toRequest(incoming));
    } catch {
      response = new Response(JSON.stringify({ error: { code: 'invalid_request' } }), { status: 400, headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' } });
    }
    if (outgoing.destroyed || socket.destroyed) {
      socket.destroy();
      return;
    }
    const fullyRead = incoming.complete;
    const body = Buffer.from(await response.arrayBuffer());
    const headers = Object.fromEntries(response.headers);
    if (!fullyRead) headers.connection = 'close';
    outgoing.writeHead(response.status, headers);
    outgoing.end(body, () => {
      if (!fullyRead) lingerThenClose(incoming, socket, limits.lingerMs);
    });
  });
  server.headersTimeout = limits.headersTimeoutMs;
  server.requestTimeout = limits.requestTimeoutMs;
  server.keepAliveTimeout = limits.keepAliveTimeoutMs;
  return server;
}
