/**
 * Memory Graph page
 * ─────────────────
 * Visualises the typed graph (nodes + edges) extracted from conversations.
 * Also shows the shadow-mode retrieval log so you can A/B compare graph
 * retrieval vs the legacy flat memory list before flipping live.
 */
import { useMemo, useState } from 'preact/hooks';
import { Network, Activity, Filter } from 'lucide-preact';
import { PageHeader, Tab } from '@/components/PageHeader';
import { PageState } from '@/components/PageState';
import { useFetch } from '@/lib/useFetch';
import { chatId } from '@/lib/api';
import { formatRelativeTime } from '@/lib/format';

type NodeKind = 'person' | 'project' | 'decision' | 'preference' | 'tool' | 'concept' | 'event';
type GraphMode = 'off' | 'shadow' | 'live';

interface GraphNode {
  id: number;
  kind: NodeKind;
  label: string;
  summary: string;
  attributes: string;
  importance: number;
  salience: number;
  source_memory_ids: string;
  created_at: number;
  accessed_at: number;
}

interface GraphEdge {
  id: number;
  src_node_id: number;
  dst_node_id: number;
  relation: string;
  weight: number;
  source_memory_id: number | null;
  created_at: number;
}

interface RetrievalEntry {
  id: number;
  query: string;
  flat_ids: string;
  graph_ids: string;
  mode: GraphMode;
  created_at: number;
}

const KIND_COLOR: Record<NodeKind, string> = {
  person:     'var(--color-accent)',
  project:    'var(--color-status-running)',
  decision:   'var(--color-priority-high)',
  preference: 'var(--color-priority-medium)',
  tool:       'var(--color-status-done)',
  concept:    'var(--color-text-muted)',
  event:      'var(--color-status-failed)',
};

const KIND_ORDER: ('all' | NodeKind)[] = ['all', 'person', 'project', 'decision', 'preference', 'tool', 'concept', 'event'];

export function MemoryGraph() {
  const [view, setView] = useState<'graph' | 'log'>('graph');
  const [filter, setFilter] = useState<'all' | NodeKind>('all');

  return (
    <div class="flex flex-col h-full">
      <PageHeader
        title="Memory Graph"
        actions={<ModeBadge />}
        tabs={
          <>
            <Tab label="Graph" active={view === 'graph'} onClick={() => setView('graph')} />
            <Tab label="Retrieval log" active={view === 'log'} onClick={() => setView('log')} />
            {view === 'graph' && (
              <>
                <span class="mx-2 h-4 w-px bg-[var(--color-border)]" />
                {KIND_ORDER.map((k) => (
                  <Tab
                    key={k}
                    label={k === 'all' ? 'All kinds' : k}
                    active={filter === k}
                    onClick={() => setFilter(k)}
                  />
                ))}
              </>
            )}
          </>
        }
      />

      <div class="px-6 py-3 border-b border-[var(--color-border)] bg-[var(--color-elevated)]/40">
        <p class="text-[11px] text-[var(--color-text-muted)] leading-snug">
          Memory V2 represents memories as a typed graph (entity, topic, preference, event…) connected
          by relations (works_on, prefers, leads…). Shadow mode runs graph retrieval alongside the flat
          list and logs the diff. Flip to live in Settings → Memory V2.
        </p>
      </div>

      {view === 'graph' && <GraphView filter={filter} />}
      {view === 'log' && <RetrievalLogView />}
    </div>
  );
}

// ── Mode badge ────────────────────────────────────────────────────────

function ModeBadge() {
  const { data } = useFetch<{ mode: GraphMode }>(
    `/api/memory-graph?chatId=${encodeURIComponent(chatId)}`,
  );
  const mode = data?.mode ?? 'off';
  const color =
    mode === 'live' ? 'var(--color-status-done)'
    : mode === 'shadow' ? 'var(--color-priority-medium)'
    : 'var(--color-text-faint)';
  return (
    <span
      class="text-[10.5px] font-mono uppercase px-2 py-0.5 rounded tabular-nums"
      style={{
        backgroundColor: 'color-mix(in srgb, ' + color + ' 18%, transparent)',
        color,
      }}
      title="Change in Settings → Memory V2"
    >
      {mode}
    </span>
  );
}

// ── Graph view ────────────────────────────────────────────────────────

function GraphView({ filter }: { filter: 'all' | NodeKind }) {
  const { data, loading, error } = useFetch<{
    nodes: GraphNode[];
    edges: GraphEdge[];
    counts: { nodes: number; edges: number };
    mode: GraphMode;
  }>(`/api/memory-graph?chatId=${encodeURIComponent(chatId)}`);

  const [selected, setSelected] = useState<number | null>(null);

  const filteredNodes = useMemo(() => {
    if (!data) return [];
    if (filter === 'all') return data.nodes;
    return data.nodes.filter((n) => n.kind === filter);
  }, [data, filter]);

  const edgesByNode = useMemo(() => {
    const m = new Map<number, GraphEdge[]>();
    if (!data) return m;
    for (const e of data.edges) {
      if (!m.has(e.src_node_id)) m.set(e.src_node_id, []);
      if (!m.has(e.dst_node_id)) m.set(e.dst_node_id, []);
      m.get(e.src_node_id)!.push(e);
      m.get(e.dst_node_id)!.push(e);
    }
    return m;
  }, [data]);

  const nodeById = useMemo(() => {
    const m = new Map<number, GraphNode>();
    if (!data) return m;
    for (const n of data.nodes) m.set(n.id, n);
    return m;
  }, [data]);

  if (error) return <PageState error={error} />;
  if (loading && !data) return <PageState loading />;
  if (!data || data.counts.nodes === 0) {
    return (
      <PageState
        empty
        emptyTitle="Graph is empty"
        emptyDescription="The graph populates as the agent extracts entities and relations from your conversations. Run the backfill script to seed from existing memories."
      />
    );
  }

  return (
    <div class="flex-1 overflow-hidden flex">
      {/* Left: node list */}
      <div class="w-1/2 overflow-y-auto border-r border-[var(--color-border)]">
        <div class="px-6 py-2 text-[11px] text-[var(--color-text-muted)] border-b border-[var(--color-border)] flex items-center gap-3">
          <Network size={12} /> {filteredNodes.length} nodes
          <span class="text-[var(--color-text-faint)]">·</span>
          <Activity size={12} /> {data.counts.edges} edges
        </div>
        {filteredNodes.map((n) => {
          const isSelected = selected === n.id;
          const edgeCount = edgesByNode.get(n.id)?.length ?? 0;
          return (
            <div
              key={n.id}
              onClick={() => setSelected(isSelected ? null : n.id)}
              class={[
                'border-b border-[var(--color-border)] px-6 py-2.5 cursor-pointer transition-colors',
                isSelected ? 'bg-[var(--color-elevated)]' : 'hover:bg-[var(--color-elevated)]/60',
              ].join(' ')}
            >
              <div class="flex items-center gap-2">
                <span
                  class="text-[10px] font-mono uppercase px-1.5 py-0.5 rounded"
                  style={{
                    backgroundColor: 'color-mix(in srgb, ' + KIND_COLOR[n.kind] + ' 18%, transparent)',
                    color: KIND_COLOR[n.kind],
                  }}
                >
                  {n.kind}
                </span>
                <span class="text-[13px] text-[var(--color-text)] truncate flex-1">{n.label}</span>
                <span class="text-[10px] text-[var(--color-text-faint)] tabular-nums">
                  {edgeCount} edges
                </span>
                <span class="font-mono text-[10.5px] tabular-nums text-[var(--color-text-muted)]">
                  {n.salience.toFixed(1)}
                </span>
              </div>
              {n.summary && (
                <div class="text-[11.5px] text-[var(--color-text-muted)] mt-0.5 truncate leading-snug">
                  {n.summary}
                </div>
              )}
            </div>
          );
        })}
      </div>

      {/* Right: node detail */}
      <div class="w-1/2 overflow-y-auto">
        {selected === null ? (
          <div class="h-full flex items-center justify-center text-[12px] text-[var(--color-text-muted)] px-6">
            Select a node to see connected edges.
          </div>
        ) : (
          <NodeDetail
            node={nodeById.get(selected)!}
            edges={edgesByNode.get(selected) || []}
            nodeById={nodeById}
            onJump={(id) => setSelected(id)}
          />
        )}
      </div>
    </div>
  );
}

function NodeDetail({
  node, edges, nodeById, onJump,
}: {
  node: GraphNode;
  edges: GraphEdge[];
  nodeById: Map<number, GraphNode>;
  onJump: (id: number) => void;
}) {
  let attrs: Record<string, unknown> = {};
  try { attrs = JSON.parse(node.attributes || '{}'); } catch { /* ignore */ }
  const attrEntries = Object.entries(attrs);
  let sourceIds: number[] = [];
  try { sourceIds = JSON.parse(node.source_memory_ids || '[]'); } catch { /* ignore */ }

  return (
    <div class="px-6 py-4">
      <div class="flex items-center gap-2 mb-2">
        <span
          class="text-[10px] font-mono uppercase px-1.5 py-0.5 rounded"
          style={{
            backgroundColor: 'color-mix(in srgb, ' + KIND_COLOR[node.kind] + ' 18%, transparent)',
            color: KIND_COLOR[node.kind],
          }}
        >
          {node.kind}
        </span>
        <span class="text-[10px] text-[var(--color-text-faint)] font-mono">#{node.id}</span>
      </div>
      <h2 class="text-[16px] font-semibold text-[var(--color-text)] mb-1">{node.label}</h2>
      {node.summary && (
        <p class="text-[12.5px] text-[var(--color-text-muted)] mb-3 leading-relaxed">{node.summary}</p>
      )}

      <div class="flex items-center gap-4 mb-4 text-[11px] text-[var(--color-text-muted)]">
        <span>importance <span class="font-mono text-[var(--color-text)] tabular-nums">{node.importance.toFixed(2)}</span></span>
        <span>salience <span class="font-mono text-[var(--color-text)] tabular-nums">{node.salience.toFixed(2)}</span></span>
        <span>last seen <span class="font-mono text-[var(--color-text)] tabular-nums">{formatRelativeTime(node.accessed_at)}</span></span>
      </div>

      {attrEntries.length > 0 && (
        <div class="mb-4">
          <div class="text-[10.5px] uppercase font-mono text-[var(--color-text-muted)] mb-1.5">Attributes</div>
          <div class="bg-[var(--color-elevated)] border border-[var(--color-border)] rounded p-2.5 space-y-1">
            {attrEntries.map(([k, v]) => (
              <div key={k} class="flex items-start gap-2 text-[12px]">
                <span class="font-mono text-[var(--color-text-muted)] shrink-0">{k}</span>
                <span class="text-[var(--color-text)] break-words">{String(v)}</span>
              </div>
            ))}
          </div>
        </div>
      )}

      <div class="mb-4">
        <div class="text-[10.5px] uppercase font-mono text-[var(--color-text-muted)] mb-1.5">Edges ({edges.length})</div>
        {edges.length === 0 ? (
          <div class="text-[12px] text-[var(--color-text-faint)] italic">No edges connect this node yet.</div>
        ) : (
          <div class="space-y-1">
            {edges.map((e) => {
              const isOutgoing = e.src_node_id === node.id;
              const otherId = isOutgoing ? e.dst_node_id : e.src_node_id;
              const other = nodeById.get(otherId);
              if (!other) return null;
              return (
                <button
                  key={e.id}
                  type="button"
                  onClick={() => onJump(otherId)}
                  class="w-full flex items-center gap-2 bg-[var(--color-card)] border border-[var(--color-border)] hover:border-[var(--color-accent)] rounded px-2.5 py-1.5 text-left transition-colors"
                >
                  <span class="text-[10.5px] text-[var(--color-text-faint)] w-3 shrink-0">{isOutgoing ? '→' : '←'}</span>
                  <span class="text-[11px] font-mono text-[var(--color-accent)]">{e.relation}</span>
                  <span class="text-[12px] text-[var(--color-text)] truncate flex-1">{other.label}</span>
                  <span
                    class="text-[10px] font-mono uppercase px-1 py-0.5 rounded shrink-0"
                    style={{
                      backgroundColor: 'color-mix(in srgb, ' + KIND_COLOR[other.kind] + ' 18%, transparent)',
                      color: KIND_COLOR[other.kind],
                    }}
                  >
                    {other.kind}
                  </span>
                  <span class="text-[10px] font-mono text-[var(--color-text-muted)] tabular-nums w-8 text-right shrink-0">
                    {e.weight.toFixed(1)}
                  </span>
                </button>
              );
            })}
          </div>
        )}
      </div>

      {sourceIds.length > 0 && (
        <div>
          <div class="text-[10.5px] uppercase font-mono text-[var(--color-text-muted)] mb-1.5">Source memories</div>
          <div class="flex flex-wrap gap-1">
            {sourceIds.map((id) => (
              <span
                key={id}
                class="font-mono text-[10.5px] bg-[var(--color-card)] border border-[var(--color-border)] px-1.5 py-0.5 rounded"
              >
                #{id}
              </span>
            ))}
          </div>
        </div>
      )}
    </div>
  );
}

// ── Retrieval log view ────────────────────────────────────────────────

function RetrievalLogView() {
  const { data, loading, error } = useFetch<{ entries: RetrievalEntry[] }>(
    `/api/memory-graph/retrieval-log?chatId=${encodeURIComponent(chatId)}&limit=100`,
  );
  if (error) return <PageState error={error} />;
  if (loading && !data) return <PageState loading />;
  const entries = data?.entries ?? [];
  if (entries.length === 0) {
    return (
      <PageState
        empty
        emptyTitle="No retrieval comparisons yet"
        emptyDescription="Shadow mode logs flat vs graph retrieval for every turn. Enable shadow mode in Settings → Memory V2 and chat once to populate."
      />
    );
  }

  return (
    <div class="flex-1 overflow-y-auto">
      <div class="px-6 py-2 text-[11px] text-[var(--color-text-muted)] border-b border-[var(--color-border)] flex items-center gap-2">
        <Filter size={12} /> {entries.length} retrieval comparisons
      </div>
      {entries.map((entry) => <RetrievalRow key={entry.id} entry={entry} />)}
    </div>
  );
}

function RetrievalRow({ entry }: { entry: RetrievalEntry }) {
  let flatIds: number[] = [];
  let graphIds: number[] = [];
  try { flatIds = JSON.parse(entry.flat_ids || '[]'); } catch { /* ignore */ }
  try { graphIds = JSON.parse(entry.graph_ids || '[]'); } catch { /* ignore */ }

  const flatSet = new Set(flatIds);
  const graphSet = new Set(graphIds);
  const overlap = flatIds.filter((id) => graphSet.has(id));
  const onlyFlat = flatIds.filter((id) => !graphSet.has(id));
  const onlyGraph = graphIds.filter((id) => !flatSet.has(id));

  return (
    <div class="border-b border-[var(--color-border)] px-6 py-3">
      <div class="flex items-center gap-2 mb-2">
        <span class="text-[10.5px] font-mono uppercase px-1.5 py-0.5 rounded bg-[var(--color-elevated)] text-[var(--color-text-muted)]">
          {entry.mode}
        </span>
        <span class="text-[12.5px] text-[var(--color-text)] flex-1 truncate">{entry.query || '(no query)'}</span>
        <span class="text-[10px] text-[var(--color-text-faint)] tabular-nums">
          {formatRelativeTime(entry.created_at)}
        </span>
      </div>
      <div class="grid grid-cols-3 gap-3 text-[11px]">
        <IdGroup label="Overlap" color="var(--color-status-done)" ids={overlap} />
        <IdGroup label="Only flat" color="var(--color-priority-medium)" ids={onlyFlat} />
        <IdGroup label="Only graph" color="var(--color-accent)" ids={onlyGraph} />
      </div>
    </div>
  );
}

function IdGroup({ label, color, ids }: { label: string; color: string; ids: number[] }) {
  return (
    <div>
      <div class="text-[10.5px] font-mono uppercase mb-1" style={{ color }}>
        {label} <span class="tabular-nums">({ids.length})</span>
      </div>
      <div class="flex flex-wrap gap-1">
        {ids.length === 0 ? (
          <span class="text-[10.5px] text-[var(--color-text-faint)] italic">—</span>
        ) : (
          ids.map((id) => (
            <span
              key={id}
              class="font-mono text-[10.5px] bg-[var(--color-card)] border border-[var(--color-border)] px-1.5 py-0.5 rounded tabular-nums"
            >
              #{id}
            </span>
          ))
        )}
      </div>
    </div>
  );
}
