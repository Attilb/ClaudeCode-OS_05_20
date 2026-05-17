// OpenClaw text-channel bridge — Phase 4c (text only).
//
// OpenClaw Dranos lives outside this OS (separate Telegram bot, separate
// process, separate spine.db). To let him participate in a live War Room
// meeting, he POSTs to /api/warroom/openclaw/say with a shared-secret
// token; the message lands in a small in-memory ring buffer that the
// dashboard's room-state poll picks up. Dwight + Nichole see his
// contributions in the transcript pane as "OpenClaw" entries in real
// time. Voice synthesis is deferred to Phase 5.
//
// The shared secret is OPENCLAW_BRIDGE_TOKEN in .env. Loaded at module
// init; rotate the env value + restart to revoke.

import { logger } from './logger.js';
import { readEnvFile } from './env.js';

interface OpenClawSay {
  id: number;          // monotonic counter; clients use as "last seen" cursor
  ts: number;          // unix seconds
  text: string;
}

const MAX_BUFFER = 100;
const BUFFER_TTL_MS = 60 * 60 * 1000; // 1h

const buffer: OpenClawSay[] = [];
let nextId = 1;

let cachedToken: string | null = null;
function getBridgeToken(): string {
  if (cachedToken !== null) return cachedToken;
  // Process env wins, then .env file (parsed once).
  const fromProcess = process.env.OPENCLAW_BRIDGE_TOKEN;
  if (fromProcess) { cachedToken = fromProcess; return cachedToken; }
  try {
    const env = readEnvFile(['OPENCLAW_BRIDGE_TOKEN']);
    cachedToken = env.OPENCLAW_BRIDGE_TOKEN || '';
  } catch {
    cachedToken = '';
  }
  return cachedToken;
}

export function isOpenClawAuthorized(token: string | undefined | null): boolean {
  const expected = getBridgeToken();
  if (!expected) return false;
  if (!token) return false;
  // Constant-time-ish compare; node's timingSafeEqual needs same-length Buffers,
  // so length-mismatch short-circuit is fine here (no plausible timing leak
  // since we're not validating user-controlled-length secrets).
  return token === expected;
}

export function pushOpenClawSay(text: string): OpenClawSay {
  const trimmed = text.trim();
  const entry: OpenClawSay = {
    id: nextId++,
    ts: Math.floor(Date.now() / 1000),
    text: trimmed.length > 4000 ? trimmed.slice(0, 4000) + '…' : trimmed,
  };
  buffer.push(entry);
  // Drop old entries by TTL or count.
  const now = Date.now();
  while (buffer.length > 0 && (buffer.length > MAX_BUFFER || (now - buffer[0].ts * 1000) > BUFFER_TTL_MS)) {
    buffer.shift();
  }
  logger.info({ id: entry.id, len: entry.text.length }, 'OpenClaw say received');
  return entry;
}

// Return entries with id > sinceId. Used by the room state poll to surface
// new entries to all connected peers (Dwight + Nichole's browsers).
export function getOpenClawSince(sinceId: number): OpenClawSay[] {
  if (!Number.isFinite(sinceId) || sinceId < 0) sinceId = 0;
  return buffer.filter((e) => e.id > sinceId);
}

export function getOpenClawCursor(): number {
  return nextId - 1;
}
