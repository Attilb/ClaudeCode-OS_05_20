/**
 * Scratchpad page
 * ───────────────
 * Shows the agent's OWN observations / opinions about the user.
 * Distinct from Memories (which are facts the user actually shared).
 *
 * Layout mirrors Memories.tsx for visual consistency.
 */
import { useEffect, useMemo, useState } from 'preact/hooks';
import {
  ChevronRight, Plus, Pin, Check, X as XIcon, Trash2,
  Eye, Lightbulb, HelpCircle, MessageCircle,
} from 'lucide-preact';
import { PageHeader, Tab } from '@/components/PageHeader';
import { PageState } from '@/components/PageState';
import { formatRelativeTime } from '@/lib/format';
import { chatId, apiGet, apiPost, apiPatch, apiDelete } from '@/lib/api';
import { pushToast } from '@/lib/toasts';

type Kind = 'observation' | 'hypothesis' | 'opinion' | 'open_question';

interface Note {
  id: number;
  agent_id: string;
  chat_id: string;
  note: string;
  kind: Kind;
  confidence: number;
  related_memory_ids: number[];
  validated: number; // -1 contradicted | 0 unconfirmed | 1 confirmed
  pinned: number;
  created_at: number;
  updated_at: number;
}

const KIND_META: Record<Kind, { label: string; icon: typeof Eye; color: string }> = {
  observation:   { label: 'Observation',   icon: Eye,           color: 'var(--color-accent)' },
  hypothesis:    { label: 'Hypothesis',    icon: Lightbulb,     color: 'var(--color-priority-medium)' },
  opinion:       { label: 'Opinion',       icon: MessageCircle, color: 'var(--color-priority-high)' },
  open_question: { label: 'Open question', icon: HelpCircle,    color: 'var(--color-text-muted)' },
};

const KIND_ORDER: (Kind | 'all')[] = ['all', 'observation', 'hypothesis', 'opinion', 'open_question'];

export function Scratchpad() {
  const [filter, setFilter] = useState<Kind | 'all'>('all');
  const [notes, setNotes] = useState<Note[]>([]);
  const [total, setTotal] = useState(0);
  const [enabled, setEnabled] = useState<boolean>(true);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [composerOpen, setComposerOpen] = useState(false);
  const [expanded, setExpanded] = useState<Set<number>>(new Set());

  async function load() {
    try {
      setLoading(true);
      const data = await apiGet<{ notes: Note[]; total: number; enabled: boolean }>(
        `/api/scratchpad?chatId=${encodeURIComponent(chatId)}&limit=200`,
      );
      setNotes(data.notes);
      setTotal(data.total);
      setEnabled(data.enabled);
      setError(null);
    } catch (err: any) { setError(err?.message || String(err)); }
    finally { setLoading(false); }
  }

  useEffect(() => { void load(); }, []);

  const filtered = useMemo(() => {
    if (filter === 'all') return notes;
    return notes.filter((n) => n.kind === filter);
  }, [notes, filter]);

  function toggleExpand(id: number) {
    setExpanded((prev) => {
      const next = new Set(prev);
      if (next.has(id)) next.delete(id); else next.add(id);
      return next;
    });
  }

  async function patch(id: number, body: Partial<Note>) {
    try {
      await apiPatch(`/api/scratchpad/${id}`, body);
      await load();
    } catch (err: any) {
      pushToast({ tone: 'error', title: 'Update failed', description: err?.message || String(err) });
    }
  }

  async function remove(id: number) {
    if (!confirm('Delete this scratchpad note?')) return;
    try {
      await apiDelete(`/api/scratchpad/${id}`);
      await load();
    } catch (err: any) {
      pushToast({ tone: 'error', title: 'Delete failed', description: err?.message || String(err) });
    }
  }

  async function create(payload: { note: string; kind: Kind; confidence: number }) {
    try {
      await apiPost('/api/scratchpad', { ...payload, chatId });
      setComposerOpen(false);
      pushToast({ tone: 'success', title: 'Note added' });
      await load();
    } catch (err: any) {
      pushToast({ tone: 'error', title: 'Add failed', description: err?.message || String(err) });
    }
  }

  const countsByKind: Record<Kind, number> = {
    observation: 0, hypothesis: 0, opinion: 0, open_question: 0,
  };
  for (const n of notes) countsByKind[n.kind] = (countsByKind[n.kind] || 0) + 1;

  return (
    <div class="flex flex-col h-full">
      <PageHeader
        title="Scratchpad"
        actions={
          <>
            <span class="text-[11px] text-[var(--color-text-muted)] tabular-nums mr-2">
              {filter !== 'all' ? filtered.length + ' / ' : ''}{total} notes
            </span>
            {!enabled && (
              <span
                class="text-[10.5px] font-mono px-1.5 py-0.5 rounded mr-1"
                style={{
                  backgroundColor: 'color-mix(in srgb, var(--color-status-failed) 18%, transparent)',
                  color: 'var(--color-status-failed)',
                }}
                title="Toggle on in Settings → Memory V2"
              >
                disabled
              </span>
            )}
            <button
              type="button"
              onClick={() => setComposerOpen((v) => !v)}
              class="inline-flex items-center gap-1 px-2.5 py-1.5 rounded text-[12px] bg-[var(--color-accent-soft)] border border-[var(--color-accent)] text-[var(--color-text)] hover:bg-[var(--color-accent)]/20 transition-colors"
            >
              <Plus size={13} /> New note
            </button>
          </>
        }
        tabs={
          <>
            {KIND_ORDER.map((k) => (
              <Tab
                key={k}
                label={k === 'all' ? 'All' : KIND_META[k].label}
                active={filter === k}
                count={k === 'all' ? total : countsByKind[k]}
                onClick={() => setFilter(k)}
              />
            ))}
          </>
        }
      />

      {composerOpen && <Composer onCancel={() => setComposerOpen(false)} onSubmit={create} />}

      <div class="px-6 py-3 border-b border-[var(--color-border)] bg-[var(--color-elevated)]/40">
        <p class="text-[11px] text-[var(--color-text-muted)] leading-snug">
          Scratchpad is the agent's own observations <em>about</em> you. Distinct from Memories
          (facts you actually shared). Notes decay after 30 days unless pinned or validated.
        </p>
      </div>

      {error && <PageState error={error} />}
      {loading && notes.length === 0 && <PageState loading />}
      {!loading && !error && total === 0 && (
        <PageState
          empty
          emptyTitle="No scratchpad notes yet"
          emptyDescription="Notes are auto-extracted from conversations, or you can add them manually."
        />
      )}
      {filter !== 'all' && filtered.length === 0 && notes.length > 0 && (
        <PageState empty emptyTitle="No matches" emptyDescription={`No notes of kind "${filter}".`} />
      )}

      {filtered.length > 0 && (
        <div class="flex-1 overflow-y-auto">
          {filtered.map((n) => (
            <NoteRow
              key={n.id}
              note={n}
              expanded={expanded.has(n.id)}
              onToggle={() => toggleExpand(n.id)}
              onPatch={(body) => patch(n.id, body)}
              onDelete={() => remove(n.id)}
            />
          ))}
        </div>
      )}
    </div>
  );
}

// ── Composer ──────────────────────────────────────────────────────────

function Composer({
  onCancel, onSubmit,
}: {
  onCancel: () => void;
  onSubmit: (payload: { note: string; kind: Kind; confidence: number }) => void;
}) {
  const [note, setNote] = useState('');
  const [kind, setKind] = useState<Kind>('observation');
  const [confidence, setConfidence] = useState(0.5);

  return (
    <div class="px-6 py-3 border-b border-[var(--color-border)] bg-[var(--color-elevated)]/60">
      <div class="flex flex-col gap-2">
        <textarea
          value={note}
          onInput={(e) => setNote((e.target as HTMLTextAreaElement).value)}
          placeholder="What did you notice about the user?"
          rows={2}
          class="bg-[var(--color-card)] border border-[var(--color-border)] rounded px-2.5 py-1.5 text-[13px] text-[var(--color-text)] outline-none focus:border-[var(--color-accent)] resize-none"
        />
        <div class="flex flex-wrap items-center gap-2">
          {(['observation', 'hypothesis', 'opinion', 'open_question'] as Kind[]).map((k) => (
            <button
              key={k}
              type="button"
              onClick={() => setKind(k)}
              class={[
                'inline-flex items-center gap-1 px-2 py-1 rounded-md text-[11.5px] border transition-colors',
                kind === k
                  ? 'bg-[var(--color-accent-soft)] border-[var(--color-accent)] text-[var(--color-text)]'
                  : 'bg-[var(--color-card)] border-[var(--color-border)] text-[var(--color-text-muted)] hover:text-[var(--color-text)]',
              ].join(' ')}
            >
              {KIND_META[k].label}
            </button>
          ))}
          <div class="flex items-center gap-1.5 ml-auto">
            <span class="text-[11px] text-[var(--color-text-muted)]">Confidence</span>
            <input
              type="range"
              min={0}
              max={1}
              step={0.1}
              value={confidence}
              onInput={(e) => setConfidence(parseFloat((e.target as HTMLInputElement).value))}
              class="w-24"
            />
            <span class="font-mono text-[11px] text-[var(--color-text)] tabular-nums w-7 text-right">
              {confidence.toFixed(1)}
            </span>
          </div>
          <button
            type="button"
            onClick={onCancel}
            class="px-2.5 py-1 rounded text-[12px] text-[var(--color-text-muted)] hover:bg-[var(--color-card)] transition-colors"
          >
            Cancel
          </button>
          <button
            type="button"
            disabled={!note.trim()}
            onClick={() => onSubmit({ note: note.trim(), kind, confidence })}
            class="inline-flex items-center gap-1 px-2.5 py-1 rounded text-[12px] bg-[var(--color-accent-soft)] border border-[var(--color-accent)] text-[var(--color-text)] disabled:opacity-40 transition-colors"
          >
            <Plus size={12} /> Add
          </button>
        </div>
      </div>
    </div>
  );
}

// ── Row ───────────────────────────────────────────────────────────────

function NoteRow({
  note, expanded, onToggle, onPatch, onDelete,
}: {
  note: Note;
  expanded: boolean;
  onToggle: () => void;
  onPatch: (body: Partial<Note>) => void;
  onDelete: () => void;
}) {
  const meta = KIND_META[note.kind];
  const Icon = meta.icon;
  const validationColor =
    note.validated === 1 ? 'var(--color-status-done)'
    : note.validated === -1 ? 'var(--color-status-failed)'
    : 'var(--color-text-faint)';
  const validationLabel = note.validated === 1 ? 'confirmed' : note.validated === -1 ? 'contradicted' : 'unconfirmed';

  return (
    <div
      class={[
        'border-b border-[var(--color-border)] px-6 py-3 cursor-pointer hover:bg-[var(--color-elevated)] transition-colors',
        expanded ? 'bg-[var(--color-elevated)]' : '',
      ].join(' ')}
      onClick={onToggle}
    >
      <div class="flex items-start gap-3">
        <ChevronRight
          size={14}
          class={'mt-1 shrink-0 text-[var(--color-text-faint)] transition-transform ' + (expanded ? 'rotate-90' : '')}
        />
        <div class="flex-1 min-w-0">
          <div class="flex items-center gap-2 mb-0.5">
            <Icon size={11} style={{ color: meta.color }} />
            <span class="text-[10.5px] font-mono uppercase tracking-wide" style={{ color: meta.color }}>
              {meta.label}
            </span>
            <span class="text-[10px] font-mono text-[var(--color-text-faint)] tabular-nums">
              conf {note.confidence.toFixed(1)}
            </span>
            <span class="text-[10px] font-mono tabular-nums" style={{ color: validationColor }}>
              {validationLabel}
            </span>
            {note.pinned === 1 && <Pin size={11} class="text-[var(--color-accent)]" />}
          </div>
          <div class={'text-[13px] text-[var(--color-text)] leading-snug ' + (expanded ? '' : 'truncate')}>
            {note.note}
          </div>
          {expanded && (
            <div class="flex flex-wrap items-center gap-1.5 mt-3" onClick={(e) => e.stopPropagation()}>
              <RowButton
                active={note.pinned === 1}
                icon={Pin}
                label={note.pinned === 1 ? 'Unpin' : 'Pin'}
                onClick={() => onPatch({ pinned: note.pinned === 1 ? 0 : 1 })}
              />
              <RowButton
                active={note.validated === 1}
                icon={Check}
                label="Confirm"
                onClick={() => onPatch({ validated: note.validated === 1 ? 0 : 1 })}
                tone="success"
              />
              <RowButton
                active={note.validated === -1}
                icon={XIcon}
                label="Contradict"
                onClick={() => onPatch({ validated: note.validated === -1 ? 0 : -1 })}
                tone="danger"
              />
              <button
                type="button"
                onClick={onDelete}
                class="inline-flex items-center gap-1 px-2 py-1 rounded text-[11.5px] text-[var(--color-status-failed)] hover:bg-[var(--color-status-failed)]/10 border border-transparent hover:border-[var(--color-status-failed)]/30 transition-colors ml-auto"
              >
                <Trash2 size={11} /> Delete
              </button>
            </div>
          )}
          {expanded && note.related_memory_ids && note.related_memory_ids.length > 0 && (
            <div class="mt-2 text-[11px] text-[var(--color-text-muted)]">
              Linked memories:{' '}
              {note.related_memory_ids.map((id) => (
                <span key={id} class="font-mono text-[10.5px] bg-[var(--color-card)] border border-[var(--color-border)] px-1.5 py-0.5 rounded mr-1">
                  #{id}
                </span>
              ))}
            </div>
          )}
        </div>
        <span class="text-[10px] text-[var(--color-text-faint)] w-12 text-right shrink-0">
          {formatRelativeTime(note.updated_at || note.created_at)}
        </span>
      </div>
    </div>
  );
}

function RowButton({
  active, icon: Icon, label, onClick, tone = 'neutral',
}: {
  active: boolean;
  icon: typeof Pin;
  label: string;
  onClick: () => void;
  tone?: 'neutral' | 'success' | 'danger';
}) {
  const toneColor =
    tone === 'success' ? 'var(--color-status-done)'
    : tone === 'danger' ? 'var(--color-status-failed)'
    : 'var(--color-accent)';
  return (
    <button
      type="button"
      onClick={onClick}
      class="inline-flex items-center gap-1 px-2 py-1 rounded text-[11.5px] border transition-colors"
      style={{
        backgroundColor: active ? 'color-mix(in srgb, ' + toneColor + ' 18%, transparent)' : 'var(--color-card)',
        borderColor: active ? toneColor : 'var(--color-border)',
        color: active ? toneColor : 'var(--color-text-muted)',
      }}
    >
      <Icon size={11} /> {label}
    </button>
  );
}
