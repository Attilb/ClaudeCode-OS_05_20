/**
 * Parallel-fire guard: prevents two concurrent campaign-fire dispatches
 * to the same agent from reaching the dialer.
 *
 * Before a claimed mission task is executed, the guard checks whether:
 *   1. The task's title matches a blocked pattern (case-insensitive regex), AND
 *   2. The same agent already has another in-flight (running) task whose
 *      title matches the SAME blocked pattern, AND
 *   3. That in-flight task started less than 60 minutes ago.
 *
 * If all three hold, the new task is refused (marked failed) before
 * the agent subprocess is spawned.
 *
 * Patterns are loaded from src/runtime/parallel-block-patterns.json
 * (configurable, no code change needed to add new patterns).
 */

import { readFileSync } from 'node:fs';
import { execSync } from 'node:child_process';
import { resolve } from 'node:path';

import { PROJECT_ROOT } from './config.js';
import { getMissionTasks, completeMissionTask } from './db.js';
import type { MissionTask } from './db.js';
import { logger } from './logger.js';

// ── Pattern types ────────────────────────────────────────────────────

interface RawPattern {
  pattern: string;
  description: string;
}

interface CompiledPattern {
  regex: RegExp;
  source: string;
  description: string;
}

// ── Pattern loading ──────────────────────────────────────────────────

const PATTERNS_PATH = resolve(
  PROJECT_ROOT,
  'src',
  'runtime',
  'parallel-block-patterns.json',
);

/** Cached compiled patterns. Loaded once at first use, not at import time,
 *  so the module can be imported in tests without the file existing. */
let _patterns: CompiledPattern[] | null = null;

function getPatterns(): CompiledPattern[] {
  if (_patterns !== null) return _patterns;
  try {
    const raw = readFileSync(PATTERNS_PATH, 'utf-8');
    const entries = JSON.parse(raw) as RawPattern[];
    _patterns = entries.map((e) => ({
      regex: new RegExp(e.pattern, 'i'),
      source: e.pattern,
      description: e.description,
    }));
    logger.info(
      { count: _patterns.length, path: PATTERNS_PATH },
      'Loaded parallel-fire block patterns',
    );
  } catch (err) {
    logger.warn(
      { err, path: PATTERNS_PATH },
      'Failed to load parallel-fire block patterns; guard disabled',
    );
    _patterns = [];
  }
  return _patterns;
}

/** Force-reload patterns from disk (useful after hot-editing the JSON). */
export function reloadBlockPatterns(): void {
  _patterns = null;
  getPatterns();
}

// ── Matching ─────────────────────────────────────────────────────────

/** Returns the first pattern that matches `title`, or null. */
function matchTitle(title: string): CompiledPattern | null {
  for (const pat of getPatterns()) {
    if (pat.regex.test(title)) return pat;
  }
  return null;
}

// ── Guard ────────────────────────────────────────────────────────────

const STALENESS_SECONDS = 60 * 60; // 60 minutes

export interface ParallelFireBlock {
  blocked: true;
  reason: string;
  conflictingTaskId: string;
  patternSource: string;
}

export interface ParallelFireClear {
  blocked: false;
}

export type ParallelFireResult = ParallelFireBlock | ParallelFireClear;

/**
 * Check whether `mission` should be blocked because another in-flight
 * task on the same agent matches the same blocked pattern.
 *
 * Call AFTER claimNextMissionTask (the task is already 'running').
 * If blocked, the caller must mark the task failed and skip execution.
 */
export function checkParallelFireBlock(
  mission: MissionTask,
): ParallelFireResult {
  // Step 1: does the new task match any blocked pattern?
  const pattern = matchTitle(mission.title);
  if (!pattern) return { blocked: false };

  // Step 2: find other running tasks for this agent
  const agentId = mission.assigned_agent;
  if (!agentId) return { blocked: false };

  const running = getMissionTasks(agentId, 'running');
  const now = Math.floor(Date.now() / 1000);

  for (const other of running) {
    // Skip self
    if (other.id === mission.id) continue;

    // Must have started recently (< 60 min)
    if (!other.started_at || now - other.started_at >= STALENESS_SECONDS) {
      continue;
    }

    // Must match the same blocked pattern (same regex source)
    const otherPattern = matchTitle(other.title);
    if (otherPattern && otherPattern.source === pattern.source) {
      const reason =
        `parallel-fire-block: agent ${agentId} already has task ${other.id} ` +
        `created ${new Date(other.started_at * 1000).toISOString()} ` +
        `matching pattern "${pattern.source}"`;
      return {
        blocked: true,
        reason,
        conflictingTaskId: other.id,
        patternSource: pattern.source,
      };
    }
  }

  return { blocked: false };
}

/**
 * Convenience: check + refuse in one call. If blocked, marks the mission
 * as failed, posts to All chat via notify.sh, and returns the block reason.
 * If clear, returns null.
 */
export function enforceParallelFireBlock(
  mission: MissionTask,
): string | null {
  const result = checkParallelFireBlock(mission);
  if (!result.blocked) return null;

  // Mark the task as failed in the DB
  completeMissionTask(mission.id, null, 'failed', result.reason);

  logger.warn(
    {
      missionId: mission.id,
      title: mission.title,
      conflictingTaskId: result.conflictingTaskId,
      patternSource: result.patternSource,
      agentId: mission.assigned_agent,
    },
    'Parallel-fire block: refusing duplicate dispatch',
  );

  // Notify All chat via notify.sh (best-effort, don't let it block us)
  try {
    const notifyScript = resolve(PROJECT_ROOT, 'scripts', 'notify.sh');
    const msg =
      `BLOCKED parallel campaign dispatch: "${mission.title}" rejected ` +
      `because ${mission.assigned_agent} already running ${result.conflictingTaskId}.`;
    execSync(`"${notifyScript}" "${msg.replace(/"/g, '\\"')}"`, {
      timeout: 5_000,
      stdio: 'ignore',
    });
  } catch {
    // Notification failure is non-fatal
    logger.debug(
      { missionId: mission.id },
      'notify.sh call failed (non-fatal)',
    );
  }

  return result.reason;
}
