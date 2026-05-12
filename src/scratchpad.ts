/**
 * Agent Scratchpad
 * ────────────────
 * A second-class memory store distinct from the `memories` table.
 *
 * Memories = facts the user has shared.
 * Scratchpad = inferences, opinions, hypotheses, and open questions the agent
 *              forms ABOUT the user that the user did not explicitly state.
 *
 * Two surfaces:
 *  1) `addScratchpadNote()` — called by the agent (or extraction job) to
 *     record an observation.
 *  2) `buildScratchpadBlock()` — injected into the prompt alongside memories.
 *
 * Feature-flagged via dashboard_settings → 'memory_scratchpad_enabled'.
 */
import Database from 'better-sqlite3';
import path from 'path';
import { STORE_DIR } from './config.js';
import { logger } from './logger.js';

export type ScratchpadKind = 'observation' | 'hypothesis' | 'opinion' | 'open_question';

export interface ScratchpadNote {
  id: number;
  agent_id: string;
  chat_id: string;
  note: string;
  kind: ScratchpadKind;
  confidence: number;
  related_memory_ids: number[];
  validated: number; // -1 contradicted | 0 unconfirmed | 1 confirmed
  pinned: number;
  created_at: number;
  updated_at: number;
}

let _db: Database.Database | null = null;
function getDb(): Database.Database {
  if (_db) return _db;
  _db = new Database(path.join(STORE_DIR, 'claudeclaw.db'));
  _db.pragma('journal_mode = WAL');
  _db.pragma('busy_timeout = 5000');
  return _db;
}

// ── Feature flag helpers ────────────────────────────────────────────
export function isScratchpadEnabled(): boolean {
  try {
    const row = getDb()
      .prepare(`SELECT value FROM dashboard_settings WHERE key = 'memory_scratchpad_enabled'`)
      .get() as { value: string } | undefined;
    if (row?.value === 'on') return true;
    if (row?.value === 'off') return false;
  } catch {
    /* table may not exist on first run */
  }
  return process.env.MEMORY_SCRATCHPAD_ENABLED !== 'false';
}

// ── CRUD ────────────────────────────────────────────────────────────
export function addScratchpadNote(input: {
  agent_id: string;
  chat_id: string;
  note: string;
  kind?: ScratchpadKind;
  confidence?: number;
  related_memory_ids?: number[];
}): number {
  const stmt = getDb().prepare(`
    INSERT INTO agent_scratchpad
      (agent_id, chat_id, note, kind, confidence, related_memory_ids, created_at, updated_at)
    VALUES (?, ?, ?, ?, ?, ?, strftime('%s','now'), strftime('%s','now'))
  `);
  const r = stmt.run(
    input.agent_id,
    input.chat_id,
    input.note,
    input.kind ?? 'observation',
    input.confidence ?? 0.5,
    JSON.stringify(input.related_memory_ids ?? []),
  );
  return Number(r.lastInsertRowid);
}

export function listScratchpadNotes(
  agentId: string,
  chatId: string,
  opts: { limit?: number; pinnedFirst?: boolean; kind?: ScratchpadKind } = {},
): ScratchpadNote[] {
  const limit = opts.limit ?? 50;
  const order = opts.pinnedFirst ? `pinned DESC, created_at DESC` : `created_at DESC`;
  let where = `agent_id = ? AND chat_id = ?`;
  const args: any[] = [agentId, chatId];
  if (opts.kind) {
    where += ` AND kind = ?`;
    args.push(opts.kind);
  }
  const rows = getDb()
    .prepare(`SELECT * FROM agent_scratchpad WHERE ${where} ORDER BY ${order} LIMIT ?`)
    .all(...args, limit) as any[];
  return rows.map((r) => ({ ...r, related_memory_ids: JSON.parse(r.related_memory_ids || '[]') }));
}

export function getScratchpadNote(id: number): ScratchpadNote | null {
  const r = getDb().prepare(`SELECT * FROM agent_scratchpad WHERE id = ?`).get(id) as any;
  if (!r) return null;
  return { ...r, related_memory_ids: JSON.parse(r.related_memory_ids || '[]') };
}

export function updateScratchpadNote(
  id: number,
  patch: { note?: string; kind?: ScratchpadKind; confidence?: number; pinned?: number; validated?: number },
): void {
  const fields: string[] = [];
  const args: any[] = [];
  if (patch.note !== undefined) {
    fields.push('note = ?');
    args.push(patch.note);
  }
  if (patch.kind !== undefined) {
    fields.push('kind = ?');
    args.push(patch.kind);
  }
  if (patch.confidence !== undefined) {
    fields.push('confidence = ?');
    args.push(patch.confidence);
  }
  if (patch.pinned !== undefined) {
    fields.push('pinned = ?');
    args.push(patch.pinned);
  }
  if (patch.validated !== undefined) {
    fields.push('validated = ?');
    args.push(patch.validated);
  }
  if (fields.length === 0) return;
  fields.push(`updated_at = strftime('%s','now')`);
  args.push(id);
  getDb().prepare(`UPDATE agent_scratchpad SET ${fields.join(', ')} WHERE id = ?`).run(...args);
}

export function deleteScratchpadNote(id: number): void {
  getDb().prepare(`DELETE FROM agent_scratchpad WHERE id = ?`).run(id);
}

export function countScratchpadNotes(agentId: string, chatId: string): number {
  const r = getDb()
    .prepare(`SELECT COUNT(*) AS n FROM agent_scratchpad WHERE agent_id = ? AND chat_id = ?`)
    .get(agentId, chatId) as { n: number };
  return r.n;
}

// ── Prompt injection ────────────────────────────────────────────────
/**
 * Build the [Agent scratchpad] block prepended to each Claude turn.
 * Returns empty string if disabled or empty.
 */
export function buildScratchpadBlock(agentId: string, chatId: string, limit = 8): string {
  if (!isScratchpadEnabled()) return '';
  const notes = listScratchpadNotes(agentId, chatId, { limit, pinnedFirst: true });
  if (notes.length === 0) return '';
  const lines = notes.map((n) => {
    const conf = n.confidence.toFixed(1);
    const validationMark = n.validated === 1 ? '✓' : n.validated === -1 ? '✗' : '';
    const pinned = n.pinned ? '📌 ' : '';
    return `- ${pinned}[${n.kind} · conf ${conf}${validationMark ? ' · ' + validationMark : ''}] ${n.note}`;
  });
  return [
    `[Agent scratchpad — your own observations about the user, not facts they shared]`,
    lines.join('\n'),
    `[End scratchpad]`,
  ].join('\n');
}

// ── Decay ───────────────────────────────────────────────────────────
/**
 * Remove unpinned, unvalidated scratchpad notes older than `days`.
 * Pinned or user-confirmed notes are never decayed.
 */
export function decayScratchpad(days = 30): number {
  const cutoff = Math.floor(Date.now() / 1000) - days * 86400;
  const r = getDb()
    .prepare(
      `DELETE FROM agent_scratchpad
       WHERE pinned = 0 AND validated <= 0 AND created_at < ?`,
    )
    .run(cutoff);
  if (r.changes > 0) logger.info(`[scratchpad] decayed ${r.changes} stale notes`);
  return r.changes;
}
