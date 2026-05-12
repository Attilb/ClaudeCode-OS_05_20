/**
 * Memory Graph (Memory V2)
 * ────────────────────────
 * Typed-relation memory layer that runs alongside the flat `memories` table.
 *
 * Nodes  = entities, projects, decisions, preferences, people, concepts, events.
 * Edges  = typed relations between nodes (works_on, leads, contradicts,
 *          caused_by, part_of, prefers, dislikes, mentions).
 *
 * Modes (dashboard_settings → 'memory_graph_mode'):
 *   off    → graph code is dormant; flat retrieval only.
 *   shadow → graph extraction + retrieval runs, results are LOGGED but not
 *            injected into the prompt. Use for ranking-quality comparison.
 *   live   → graph retrieval results ARE injected into the prompt alongside
 *            flat retrieval.
 */
import Database from 'better-sqlite3';
import path from 'path';
import { STORE_DIR } from './config.js';
import { logger } from './logger.js';
import { extractViaClaude } from './memory-ingest.js';

export type GraphMode = 'off' | 'shadow' | 'live';

export type NodeKind = 'person' | 'project' | 'decision' | 'preference' | 'tool' | 'concept' | 'event';
export type Relation =
  | 'works_on'
  | 'leads'
  | 'contradicts'
  | 'caused_by'
  | 'part_of'
  | 'prefers'
  | 'dislikes'
  | 'mentions'
  | 'related_to';

export interface MemoryNode {
  id: number;
  agent_id: string;
  chat_id: string;
  kind: NodeKind;
  label: string;
  summary: string;
  attributes: Record<string, unknown>;
  importance: number;
  salience: number;
  source_memory_ids: number[];
  created_at: number;
  accessed_at: number;
}

export interface MemoryEdge {
  id: number;
  agent_id: string;
  chat_id: string;
  src_node_id: number;
  dst_node_id: number;
  relation: Relation;
  weight: number;
  source_memory_id: number | null;
  created_at: number;
}

let _db: Database.Database | null = null;
function getDb(): Database.Database {
  if (_db) return _db;
  _db = new Database(path.join(STORE_DIR, 'claudeclaw.db'));
  _db.pragma('journal_mode = WAL');
  _db.pragma('busy_timeout = 5000');
  return _db;
}

// ── Feature flag ────────────────────────────────────────────────────
export function isGraphMode(): GraphMode {
  try {
    const row = getDb()
      .prepare(`SELECT value FROM dashboard_settings WHERE key = 'memory_graph_mode'`)
      .get() as { value: string } | undefined;
    if (row?.value === 'live' || row?.value === 'shadow' || row?.value === 'off') return row.value;
  } catch {
    /* settings table may not exist yet */
  }
  const env = (process.env.MEMORY_GRAPH_MODE || '').toLowerCase();
  if (env === 'live' || env === 'shadow') return env;
  return 'off';
}

// ── Node CRUD ───────────────────────────────────────────────────────
export function upsertNode(input: {
  agent_id: string;
  chat_id: string;
  kind: NodeKind;
  label: string;
  summary?: string;
  attributes?: Record<string, unknown>;
  importance?: number;
  source_memory_id?: number;
}): number {
  const existing = getDb()
    .prepare(
      `SELECT id, source_memory_ids FROM memory_nodes
       WHERE agent_id = ? AND chat_id = ? AND kind = ? AND label = ?`,
    )
    .get(input.agent_id, input.chat_id, input.kind, input.label) as
    | { id: number; source_memory_ids: string }
    | undefined;

  if (existing) {
    const ids = JSON.parse(existing.source_memory_ids || '[]') as number[];
    if (input.source_memory_id && !ids.includes(input.source_memory_id)) ids.push(input.source_memory_id);
    getDb()
      .prepare(
        `UPDATE memory_nodes SET
           summary = COALESCE(NULLIF(?, ''), summary),
           attributes = ?,
           importance = MAX(importance, ?),
           salience = MIN(salience + 0.1, 2.0),
           source_memory_ids = ?,
           accessed_at = strftime('%s','now')
         WHERE id = ?`,
      )
      .run(
        input.summary ?? '',
        JSON.stringify(input.attributes ?? {}),
        input.importance ?? 0.5,
        JSON.stringify(ids),
        existing.id,
      );
    return existing.id;
  }

  const r = getDb()
    .prepare(
      `INSERT INTO memory_nodes
         (agent_id, chat_id, kind, label, summary, attributes, importance, salience, source_memory_ids)
       VALUES (?, ?, ?, ?, ?, ?, ?, 1.0, ?)`,
    )
    .run(
      input.agent_id,
      input.chat_id,
      input.kind,
      input.label,
      input.summary ?? '',
      JSON.stringify(input.attributes ?? {}),
      input.importance ?? 0.5,
      JSON.stringify(input.source_memory_id ? [input.source_memory_id] : []),
    );
  return Number(r.lastInsertRowid);
}

export function upsertEdge(input: {
  agent_id: string;
  chat_id: string;
  src_node_id: number;
  dst_node_id: number;
  relation: Relation;
  weight?: number;
  source_memory_id?: number;
}): number {
  const existing = getDb()
    .prepare(
      `SELECT id, weight FROM memory_edges
       WHERE agent_id = ? AND chat_id = ?
         AND src_node_id = ? AND dst_node_id = ? AND relation = ?`,
    )
    .get(input.agent_id, input.chat_id, input.src_node_id, input.dst_node_id, input.relation) as
    | { id: number; weight: number }
    | undefined;

  if (existing) {
    getDb()
      .prepare(`UPDATE memory_edges SET weight = MIN(weight + 0.2, 5.0) WHERE id = ?`)
      .run(existing.id);
    return existing.id;
  }

  const r = getDb()
    .prepare(
      `INSERT INTO memory_edges
         (agent_id, chat_id, src_node_id, dst_node_id, relation, weight, source_memory_id)
       VALUES (?, ?, ?, ?, ?, ?, ?)`,
    )
    .run(
      input.agent_id,
      input.chat_id,
      input.src_node_id,
      input.dst_node_id,
      input.relation,
      input.weight ?? 1.0,
      input.source_memory_id ?? null,
    );
  return Number(r.lastInsertRowid);
}

export function listNodes(agentId: string, chatId: string, limit = 200): MemoryNode[] {
  const rows = getDb()
    .prepare(
      `SELECT * FROM memory_nodes WHERE agent_id = ? AND chat_id = ?
       ORDER BY importance * salience DESC LIMIT ?`,
    )
    .all(agentId, chatId, limit) as any[];
  return rows.map(parseNode);
}

export function listEdges(agentId: string, chatId: string, limit = 500): MemoryEdge[] {
  const rows = getDb()
    .prepare(
      `SELECT * FROM memory_edges WHERE agent_id = ? AND chat_id = ?
       ORDER BY weight DESC LIMIT ?`,
    )
    .all(agentId, chatId, limit) as any[];
  return rows as MemoryEdge[];
}

export function countGraph(agentId: string, chatId: string): { nodes: number; edges: number } {
  const n = getDb()
    .prepare(`SELECT COUNT(*) AS c FROM memory_nodes WHERE agent_id = ? AND chat_id = ?`)
    .get(agentId, chatId) as { c: number };
  const e = getDb()
    .prepare(`SELECT COUNT(*) AS c FROM memory_edges WHERE agent_id = ? AND chat_id = ?`)
    .get(agentId, chatId) as { c: number };
  return { nodes: n.c, edges: e.c };
}

function parseNode(r: any): MemoryNode {
  return {
    ...r,
    attributes: safeParse(r.attributes, {}),
    source_memory_ids: safeParse(r.source_memory_ids, []),
  };
}
function safeParse<T>(s: string, fallback: T): T {
  try {
    return JSON.parse(s);
  } catch {
    return fallback;
  }
}

// ── Retrieval ───────────────────────────────────────────────────────
/**
 * Build a prompt context block from the graph for the current query.
 *
 * Strategy:
 *   1. Find seed nodes whose label appears in the query (case-insensitive).
 *   2. Expand 1 hop along edges weighted by edge weight × node importance.
 *   3. Format as a small block listing key nodes + their top relations.
 */
export async function buildGraphContext(
  agentId: string,
  chatId: string,
  query: string,
  limit = 10,
): Promise<{ contextText: string; surfacedMemoryIds: number[] }> {
  const counts = countGraph(agentId, chatId);
  if (counts.nodes === 0) return { contextText: '', surfacedMemoryIds: [] };

  // 1. Keyword seed: nodes whose label or summary matches a query token.
  const tokens = query
    .toLowerCase()
    .split(/[^a-z0-9]+/)
    .filter((t) => t.length >= 3);
  if (tokens.length === 0) return { contextText: '', surfacedMemoryIds: [] };

  const like = tokens.map((t) => `%${t}%`);
  const placeholders = like.map(() => `(LOWER(label) LIKE ? OR LOWER(summary) LIKE ?)`).join(' OR ');
  const args: any[] = [];
  for (const t of like) {
    args.push(t, t);
  }
  const seeds = getDb()
    .prepare(
      `SELECT * FROM memory_nodes
       WHERE agent_id = ? AND chat_id = ? AND (${placeholders})
       ORDER BY importance * salience DESC LIMIT ?`,
    )
    .all(agentId, chatId, ...args, Math.min(limit, 5)) as any[];

  if (seeds.length === 0) return { contextText: '', surfacedMemoryIds: [] };

  // 2. Expand 1 hop
  const seedIds = seeds.map((s) => s.id);
  const seedSet = new Set<number>(seedIds);
  const edgesQ = `
    SELECT e.*, n2.label AS dst_label, n2.kind AS dst_kind, n2.importance AS dst_importance
    FROM memory_edges e JOIN memory_nodes n2 ON n2.id = e.dst_node_id
    WHERE e.agent_id = ? AND e.chat_id = ? AND e.src_node_id IN (${seedIds.map(() => '?').join(',')})
    ORDER BY e.weight DESC LIMIT ?
  `;
  const edges = getDb()
    .prepare(edgesQ)
    .all(agentId, chatId, ...seedIds, limit * 2) as any[];

  // 3. Format
  const lines: string[] = [];
  const surfacedMemoryIds = new Set<number>();
  for (const seed of seeds) {
    const ids: number[] = safeParse(seed.source_memory_ids, []);
    ids.forEach((id) => surfacedMemoryIds.add(id));
    const seedEdges = edges.filter((e) => e.src_node_id === seed.id).slice(0, 4);
    const rels = seedEdges.map((e) => `${e.relation} → ${e.dst_label} (${e.dst_kind})`).join('; ');
    lines.push(`- [${seed.kind}] ${seed.label}${seed.summary ? `: ${seed.summary}` : ''}${rels ? ` | ${rels}` : ''}`);
  }

  // Touch accessed_at on seeds (for salience).
  const upd = getDb().prepare(`UPDATE memory_nodes SET accessed_at = strftime('%s','now') WHERE id = ?`);
  for (const s of seeds) upd.run(s.id);

  return {
    contextText: [`[Memory graph — typed relations relevant to your message]`, lines.join('\n'), `[End graph]`].join(
      '\n',
    ),
    surfacedMemoryIds: [...surfacedMemoryIds],
  };
}

// ── Shadow-mode logging ─────────────────────────────────────────────
export function logRetrievalDiff(
  agentId: string,
  chatId: string,
  query: string,
  flatIds: number[],
  graphIds: number[],
): void {
  try {
    getDb()
      .prepare(
        `INSERT INTO memory_retrieval_log (agent_id, chat_id, query, flat_ids, graph_ids, mode)
         VALUES (?, ?, ?, ?, ?, 'shadow')`,
      )
      .run(agentId, chatId, query.slice(0, 500), JSON.stringify(flatIds), JSON.stringify(graphIds));
  } catch (err) {
    logger.warn(`[memory-graph] failed to log retrieval diff: ${(err as Error).message}`);
  }
}

export function getRetrievalLog(agentId: string, chatId: string, limit = 50): any[] {
  return getDb()
    .prepare(
      `SELECT * FROM memory_retrieval_log WHERE agent_id = ? AND chat_id = ?
       ORDER BY created_at DESC LIMIT ?`,
    )
    .all(agentId, chatId, limit) as any[];
}

// ── Extraction from a conversation turn ─────────────────────────────
const EXTRACT_PROMPT = `You are a memory-graph extractor. Read the conversation turn below and identify:
- Nodes: people, projects, decisions, preferences, tools, concepts, events that were discussed.
- Edges: typed relations between those nodes.

Return STRICT JSON in this exact shape (no markdown):
{
  "nodes": [
    { "kind": "person|project|decision|preference|tool|concept|event",
      "label": "short canonical name",
      "summary": "one short sentence about it",
      "importance": 0.0 to 1.0 }
  ],
  "edges": [
    { "src": "label of source node",
      "dst": "label of destination node",
      "relation": "works_on|leads|contradicts|caused_by|part_of|prefers|dislikes|mentions|related_to",
      "weight": 0.0 to 5.0 }
  ]
}

If nothing notable, return {"nodes":[],"edges":[]}.

Conversation turn:
"""
{TURN}
"""`;

export async function extractGraphFromTurn(
  agentId: string,
  chatId: string,
  turn: string,
  sourceMemoryId?: number,
): Promise<{ nodes: number; edges: number }> {
  if (isGraphMode() === 'off') return { nodes: 0, edges: 0 };
  const prompt = EXTRACT_PROMPT.replace('{TURN}', turn.slice(0, 4000));
  let raw = '';
  try {
    raw = await extractViaClaude(prompt, 20_000);
  } catch (err) {
    logger.warn(`[memory-graph] extraction failed: ${(err as Error).message}`);
    return { nodes: 0, edges: 0 };
  }
  if (!raw) return { nodes: 0, edges: 0 };
  let parsed: { nodes?: any[]; edges?: any[] } = {};
  try {
    const trimmed = raw.trim().replace(/^```json\s*/i, '').replace(/```$/, '');
    parsed = JSON.parse(trimmed);
  } catch {
    logger.warn(`[memory-graph] extraction returned non-JSON; skipping turn`);
    return { nodes: 0, edges: 0 };
  }
  const nodes = Array.isArray(parsed.nodes) ? parsed.nodes : [];
  const edges = Array.isArray(parsed.edges) ? parsed.edges : [];

  const labelToId = new Map<string, number>();
  for (const n of nodes) {
    if (!n?.label || !n?.kind) continue;
    const id = upsertNode({
      agent_id: agentId,
      chat_id: chatId,
      kind: n.kind,
      label: String(n.label).slice(0, 120),
      summary: String(n.summary || '').slice(0, 400),
      importance: typeof n.importance === 'number' ? Math.max(0, Math.min(1, n.importance)) : 0.5,
      source_memory_id: sourceMemoryId,
    });
    labelToId.set(String(n.label).toLowerCase(), id);
  }
  let edgeCount = 0;
  for (const e of edges) {
    if (!e?.src || !e?.dst || !e?.relation) continue;
    const src = labelToId.get(String(e.src).toLowerCase());
    const dst = labelToId.get(String(e.dst).toLowerCase());
    if (!src || !dst || src === dst) continue;
    upsertEdge({
      agent_id: agentId,
      chat_id: chatId,
      src_node_id: src,
      dst_node_id: dst,
      relation: e.relation,
      weight: typeof e.weight === 'number' ? Math.max(0, Math.min(5, e.weight)) : 1.0,
      source_memory_id: sourceMemoryId,
    });
    edgeCount++;
  }
  return { nodes: nodes.length, edges: edgeCount };
}

// ── Decay ───────────────────────────────────────────────────────────
/**
 * Decay edge weights and prune low-weight stale edges. Also reduce
 * node salience over time.
 */
export function decayGraph(): { nodesUpdated: number; edgesPruned: number } {
  const nodeUpd = getDb()
    .prepare(`UPDATE memory_nodes SET salience = MAX(salience * 0.95, 0.1)`)
    .run();
  const edgeDel = getDb()
    .prepare(
      `DELETE FROM memory_edges
       WHERE weight < 0.2 AND created_at < strftime('%s','now') - 60*86400`,
    )
    .run();
  return { nodesUpdated: nodeUpd.changes, edgesPruned: edgeDel.changes };
}
