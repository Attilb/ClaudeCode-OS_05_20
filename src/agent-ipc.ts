import http from 'http';
import { logger } from './logger.js';
import { registerIpcPort, lookupIpcPort, unregisterIpcPort } from './db.js';

type IpcHandler = (
  text: string,
  chatId: string,
  onProgress: (msg: string) => void,
) => Promise<string>;

/**
 * Start a local HTTP IPC server for this agent process. Accepts
 * POST /ipc/message { text, chatId } and streams NDJSON progress events
 * followed by the final result. Port is registered in SQLite so the main
 * dashboard can discover it.
 */
export function startAgentIpcServer(agentId: string, handler: IpcHandler): void {
  const server = http.createServer((req, res) => {
    if (req.method !== 'POST' || req.url !== '/ipc/message') {
      res.writeHead(404);
      res.end();
      return;
    }

    let body = '';
    req.on('data', (chunk: Buffer) => { body += chunk.toString(); });
    req.on('end', () => {
      void (async () => {
        try {
          const { text, chatId } = JSON.parse(body) as { text?: string; chatId?: string };
          if (!text || !chatId) {
            res.writeHead(400);
            res.end(JSON.stringify({ type: 'error', error: 'text and chatId required' }) + '\n');
            return;
          }

          res.writeHead(200, {
            'Content-Type': 'application/x-ndjson',
            'Transfer-Encoding': 'chunked',
          });

          const onProgress = (msg: string) => {
            res.write(JSON.stringify({ type: 'progress', description: msg }) + '\n');
          };

          const result = await handler(text, chatId, onProgress);
          res.write(JSON.stringify({ type: 'result', text: result }) + '\n');
          res.end();
        } catch (err) {
          const error = err instanceof Error ? err.message : String(err);
          logger.error({ err, agentId }, 'IPC handler error');
          if (!res.headersSent) res.writeHead(500);
          res.end(JSON.stringify({ type: 'error', error }) + '\n');
        }
      })();
    });
  });

  server.listen(0, '127.0.0.1', () => {
    const addr = server.address();
    const port = addr && typeof addr === 'object' ? addr.port : 0;
    registerIpcPort(agentId, port, process.pid);
    logger.info({ agentId, port }, 'Agent IPC server listening');
  });

  const cleanup = () => {
    try { unregisterIpcPort(agentId); } catch { /* best-effort */ }
  };
  process.once('exit', cleanup);
  process.once('SIGTERM', () => { cleanup(); process.exit(0); });
  process.once('SIGINT', () => { cleanup(); process.exit(0); });
}

interface IpcLine {
  type: 'progress' | 'result' | 'error';
  description?: string;
  text?: string;
  error?: string;
}

/**
 * Send a message to another agent's live IPC server. Streams progress
 * events back via onProgress and returns the final response text.
 * Throws if the agent has no registered IPC server.
 */
export async function callAgentIpc(
  agentId: string,
  text: string,
  chatId: string,
  onProgress: (msg: string) => void,
  timeoutMs: number,
): Promise<string> {
  const port = lookupIpcPort(agentId);
  if (!port) throw new Error(`Agent "${agentId}" has no IPC server registered`);

  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);

  try {
    const res = await fetch(`http://127.0.0.1:${port}/ipc/message`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ text, chatId }),
      signal: controller.signal,
    });

    if (!res.ok || !res.body) {
      throw new Error(`IPC server returned HTTP ${res.status}`);
    }

    const reader = res.body.getReader();
    const decoder = new TextDecoder();
    let resultText = '';
    let buf = '';

    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      buf += decoder.decode(value, { stream: true });
      const lines = buf.split('\n');
      buf = lines.pop() ?? '';
      for (const line of lines) {
        if (!line.trim()) continue;
        const msg = JSON.parse(line) as IpcLine;
        if (msg.type === 'progress' && msg.description) {
          onProgress(msg.description);
        } else if (msg.type === 'result') {
          resultText = msg.text ?? '';
        } else if (msg.type === 'error') {
          throw new Error(msg.error || 'IPC error from agent');
        }
      }
    }

    return resultText;
  } finally {
    clearTimeout(timer);
  }
}
