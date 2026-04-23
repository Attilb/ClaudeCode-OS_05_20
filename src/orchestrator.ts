import crypto from 'crypto';
import fs from 'fs';
import path from 'path';

import { UsageInfo } from './agent.js';
import { loadAgentConfig, listAgentIds } from './agent-config.js';
import { PROJECT_ROOT } from './config.js';
import { logToHiveMind, createMissionTask } from './db.js';
import { logger } from './logger.js';

// ── Types ────────────────────────────────────────────────────────────

export interface DelegationResult {
  agentId: string;
  text: string | null;
  usage: UsageInfo | null;
  taskId: string;
  durationMs: number;
}

export interface AgentInfo {
  id: string;
  name: string;
  description: string;
}

// ── Registry ─────────────────────────────────────────────────────────

/** Cache of available agents loaded at startup. */
let agentRegistry: AgentInfo[] = [];

/** Default timeout for a delegated task (15 min). Deep research with many
 *  tool calls (perplexity + brightdata + paper syntheses) regularly needs
 *  5-10 min; 15 min gives headroom without letting runaway loops bleed.
 *  Override per-call via the `timeoutMs` argument.
 */
const DEFAULT_TIMEOUT_MS = 15 * 60 * 1000;

/**
 * Read the shared responsibility map (AGENTS.md) once per process.
 * The map tells every agent who does what, what to delegate, and — importantly —
 * what NOT to delegate. Loaded lazily and cached.
 */
let cachedResponsibilityMap: string | null = null;
function loadSharedResponsibilityMap(): string {
  if (cachedResponsibilityMap !== null) return cachedResponsibilityMap;
  try {
    const p = path.join(PROJECT_ROOT, 'AGENTS.md');
    cachedResponsibilityMap = fs.readFileSync(p, 'utf-8');
  } catch {
    cachedResponsibilityMap = '';
  }
  return cachedResponsibilityMap;
}

/**
 * Initialize the orchestrator by scanning `agents/` for valid configs.
 * Safe to call even if no agents are configured — the registry will be empty.
 */
export function initOrchestrator(): void {
  const ids = listAgentIds();
  agentRegistry = [];

  for (const id of ids) {
    try {
      const config = loadAgentConfig(id);
      agentRegistry.push({
        id,
        name: config.name,
        description: config.description,
      });
    } catch (err) {
      // Agent config is broken (e.g. missing token) — skip it but warn
      logger.warn({ agentId: id, err }, 'Skipping agent — config load failed');
    }
  }

  logger.info(
    { agents: agentRegistry.map((a) => a.id) },
    'Orchestrator initialized',
  );
}

/** Return all agents that were successfully loaded. */
export function getAvailableAgents(): AgentInfo[] {
  return [...agentRegistry];
}

// ── Delegation ───────────────────────────────────────────────────────

/**
 * Parse a user message for delegation syntax.
 *
 * Supported forms:
 *   @agentId: prompt text
 *   @agentId prompt text   (only if agentId is a known agent)
 *   /delegate agentId prompt text
 *
 * Returns `{ agentId, prompt }` or `null` if no delegation detected.
 */
export function parseDelegation(
  message: string,
): { agentId: string; prompt: string } | null {
  // /delegate agentId prompt
  const cmdMatch = message.match(
    /^\/delegate\s+(\S+)\s+([\s\S]+)/i,
  );
  if (cmdMatch) {
    return { agentId: cmdMatch[1], prompt: cmdMatch[2].trim() };
  }

  // @agentId: prompt
  const atMatch = message.match(
    /^@(\S+?):\s*([\s\S]+)/,
  );
  if (atMatch) {
    return { agentId: atMatch[1], prompt: atMatch[2].trim() };
  }

  // @agentId prompt (only for known agents to avoid false positives)
  const atMatchNoColon = message.match(
    /^@(\S+)\s+([\s\S]+)/,
  );
  if (atMatchNoColon) {
    const candidate = atMatchNoColon[1];
    if (agentRegistry.some((a) => a.id === candidate)) {
      return { agentId: candidate, prompt: atMatchNoColon[2].trim() };
    }
  }

  return null;
}

/**
 * Delegate a task to another agent. Runs the agent's Claude Code session
 * in-process (same Node.js process) with the target agent's cwd and
 * system prompt.
 *
 * The delegation is logged to both `inter_agent_tasks` and `hive_mind`.
 *
 * @param agentId    Target agent identifier (must exist in agents/)
 * @param prompt     The task to delegate
 * @param chatId     Telegram chat ID (for DB tracking)
 * @param fromAgent  The requesting agent's ID (usually 'main')
 * @param onProgress Optional callback for status updates
 * @param timeoutMs  Maximum execution time (default 5 min)
 */
export async function delegateToAgent(
  agentId: string,
  prompt: string,
  chatId: string,
  fromAgent: string,
  onProgress?: (msg: string) => void,
  timeoutMs = DEFAULT_TIMEOUT_MS,
): Promise<DelegationResult> {
  const agent = agentRegistry.find((a) => a.id === agentId);
  if (!agent) {
    const available = agentRegistry.map((a) => a.id).join(', ') || '(none)';
    throw new Error(
      `Agent "${agentId}" not found. Available: ${available}`,
    );
  }

  // Queue the delegation as an async mission_task. The target agent's own
  // process picks it up via scheduler poll (2-30s) and delivers the result
  // to the chat via its own sendToPrimary. This keeps main responsive during
  // long-running work (deep research, multi-step shop ops) and enables
  // multi-agent parallelism (War Room, concurrent specialists).
  //
  // The prompt is wrapped with the shared responsibility map + agent system
  // prompt so the specialist sees the same context it would have had in the
  // synchronous path. Memory context is built by the scheduler at dispatch
  // time (see scheduler.ts) so we don't duplicate it here.
  const taskId = crypto.randomUUID();
  const title = prompt.slice(0, 80).replace(/\n/g, ' ');

  const sharedMap = loadSharedResponsibilityMap();
  const contextParts: string[] = [];
  if (sharedMap) {
    contextParts.push(
      `[Shared responsibility map — AGENTS.md]\n${sharedMap}\n[End shared map]`,
    );
  }
  contextParts.push(prompt);
  const wrappedPrompt = contextParts.join('\n\n');

  createMissionTask(
    taskId,
    title,
    wrappedPrompt,
    agentId,
    fromAgent,
    8, // high priority — user-initiated delegation beats scheduled tasks
    timeoutMs,
    'async',
    chatId,
  );

  logToHiveMind(
    fromAgent,
    chatId,
    'delegate',
    `Queued for ${agentId}: ${prompt.slice(0, 100)}`,
  );

  onProgress?.(`Queued for ${agent.name}`);

  return {
    agentId,
    text: `OK, ${agent.name} arbeitet dran. Meldung kommt, sobald fertig.`,
    usage: null,
    taskId,
    durationMs: 0,
  };
}
