/**
 * Memory Graph backfill
 * ─────────────────────
 * Walks the existing `memories` table and runs `extractGraphFromTurn`
 * against each row to seed `memory_nodes` and `memory_edges`. Idempotent:
 * the underlying upserts merge on (agent_id, chat_id, kind, label) so
 * re-running is safe.
 *
 * Usage:
 *   tsx scripts/graph-backfill.ts [--agent main] [--chat <chatId>] [--limit 200] [--dry]
 *
 * Notes:
 *   - Requires `memory_graph_mode` setting to NOT be 'off' (extractGraphFromTurn bails
 *     when off). The script flips it to 'shadow' temporarily if needed, then restores.
 *   - Hits the Claude API once per memory. Be mindful of cost on large datasets.
 *   - Concurrency is intentionally 1 to keep token usage predictable.
 */
import Database from 'better-sqlite3';
import path from 'path';
import { STORE_DIR } from '../src/config.js';
import { extractGraphFromTurn } from '../src/memory-graph.js';

interface MemoryRow {
  id: number;
  agent_id: string;
  chat_id: string;
  raw_text: string;
  summary: string;
  created_at: number;
}

function parseArgs(): { agent: string; chat: string | null; limit: number; dry: boolean } {
  const args = process.argv.slice(2);
  let agent = 'main';
  let chat: string | null = null;
  let limit = 200;
  let dry = false;
  for (let i = 0; i < args.length; i++) {
    const a = args[i];
    if (a === '--agent') agent = args[++i] || 'main';
    else if (a === '--chat') chat = args[++i] || null;
    else if (a === '--limit') limit = parseInt(args[++i] || '200', 10);
    else if (a === '--dry') dry = true;
  }
  return { agent, chat, limit, dry };
}

async function main() {
  const { agent, chat, limit, dry } = parseArgs();
  const db = new Database(path.join(STORE_DIR, 'claudeclaw.db'));
  db.pragma('journal_mode = WAL');

  // Make sure graph mode is at least 'shadow' so extractGraphFromTurn runs.
  const prevModeRow = db
    .prepare(`SELECT value FROM dashboard_settings WHERE key = 'memory_graph_mode'`)
    .get() as { value: string } | undefined;
  const prevMode = prevModeRow?.value || 'off';
  let mutatedSetting = false;
  if (prevMode === 'off') {
    db.prepare(
      `INSERT INTO dashboard_settings (key, value, updated_at) VALUES ('memory_graph_mode', 'shadow', strftime('%s','now'))
       ON CONFLICT(key) DO UPDATE SET value = 'shadow', updated_at = strftime('%s','now')`,
    ).run();
    mutatedSetting = true;
    console.log('[backfill] temporarily flipped memory_graph_mode: off → shadow');
  }

  const where: string[] = ['agent_id = ?'];
  const params: any[] = [agent];
  if (chat) { where.push('chat_id = ?'); params.push(chat); }
  const sql = `SELECT id, agent_id, chat_id, raw_text, summary, created_at
               FROM memories
               WHERE ${where.join(' AND ')}
               ORDER BY importance DESC, created_at DESC
               LIMIT ?`;
  params.push(limit);

  const rows = db.prepare(sql).all(...params) as MemoryRow[];
  console.log(`[backfill] found ${rows.length} memories to process (agent=${agent}${chat ? `, chat=${chat}` : ''})`);

  if (dry) {
    console.log('[backfill] dry-run: no extraction calls. First few rows:');
    for (const r of rows.slice(0, 5)) {
      console.log(`  #${r.id}  ${r.summary.slice(0, 80)}`);
    }
    return;
  }

  let totalNodes = 0;
  let totalEdges = 0;
  let processed = 0;
  const t0 = Date.now();

  for (const row of rows) {
    const turn = row.summary && row.summary !== row.raw_text
      ? `${row.summary}\n\n${row.raw_text}`
      : row.raw_text || row.summary;
    if (!turn || turn.length < 8) continue;
    try {
      const { nodes, edges } = await extractGraphFromTurn(row.agent_id, row.chat_id, turn, row.id);
      totalNodes += nodes;
      totalEdges += edges;
      processed++;
      if (processed % 5 === 0) {
        const rate = processed / ((Date.now() - t0) / 1000);
        console.log(`[backfill] ${processed}/${rows.length}  nodes=${totalNodes} edges=${totalEdges}  ${rate.toFixed(1)}/s`);
      }
    } catch (err) {
      console.warn(`[backfill] memory #${row.id} failed: ${(err as Error).message}`);
    }
  }

  console.log(`[backfill] done. processed=${processed} nodes=${totalNodes} edges=${totalEdges} elapsed=${((Date.now() - t0) / 1000).toFixed(1)}s`);

  if (mutatedSetting) {
    db.prepare(
      `UPDATE dashboard_settings SET value = ?, updated_at = strftime('%s','now') WHERE key = 'memory_graph_mode'`,
    ).run(prevMode);
    console.log(`[backfill] restored memory_graph_mode → ${prevMode}`);
  }
}

main().catch((err) => {
  console.error('[backfill] fatal:', err);
  process.exit(1);
});
