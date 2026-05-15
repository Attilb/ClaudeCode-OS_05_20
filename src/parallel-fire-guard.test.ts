import { describe, it, expect, beforeEach, vi } from 'vitest';
import {
  _initTestDatabase,
  createMissionTask,
  claimNextMissionTask,
  getMissionTask,
} from './db.js';

// Mock the config module so PROJECT_ROOT points to the worktree
vi.mock('./config.js', () => ({
  PROJECT_ROOT: process.cwd(),
}));

// Must import AFTER mocks are set up
import {
  checkParallelFireBlock,
  enforceParallelFireBlock,
  reloadBlockPatterns,
} from './parallel-fire-guard.js';

describe('parallel-fire guard', () => {
  beforeEach(() => {
    _initTestDatabase();
    reloadBlockPatterns(); // force re-read from disk
  });

  function makeMission(
    id: string,
    title: string,
    agent = 'comms',
  ) {
    createMissionTask(id, title, 'prompt for ' + title, agent, 'test', 5);
    return claimNextMissionTask(agent)!;
  }

  // ── Pattern matching ─────────────────────────────────────────────

  describe('pattern matching', () => {
    it('allows tasks that do not match any pattern', () => {
      const m = makeMission('m1', 'Run daily health check');
      const result = checkParallelFireBlock(m);
      expect(result.blocked).toBe(false);
    });

    it('does not block when no other running task exists', () => {
      const m = makeMission('m1', 'Fire 3000 batch campaign');
      const result = checkParallelFireBlock(m);
      // Only one running task (itself), so no conflict
      expect(result.blocked).toBe(false);
    });
  });

  // ── Duplicate detection ──────────────────────────────────────────

  describe('duplicate detection', () => {
    it('blocks when another running task matches "fire.*campaign"', () => {
      // First task: already running
      makeMission('m1', 'Fire 3000 batch campaign');

      // Second task: same pattern, same agent
      const m2 = makeMission('m2', 'Fire remaining campaign leads');
      const result = checkParallelFireBlock(m2);

      expect(result.blocked).toBe(true);
      if (result.blocked) {
        expect(result.patternSource).toBe('fire.*(3000|3,000|campaign)');
        expect(result.conflictingTaskId).toBe('m1');
        expect(result.reason).toContain('parallel-fire-block');
        expect(result.reason).toContain('m1');
      }
    });

    it('blocks when another running task matches "fire.*3000"', () => {
      makeMission('m1', 'Fire 3000 sms batch');
      const m2 = makeMission('m2', 'Fire 3,000 sms batch retry');
      const result = checkParallelFireBlock(m2);
      expect(result.blocked).toBe(true);
    });

    it('blocks when another running task matches "fire-pdf-sms"', () => {
      makeMission('m1', 'fire-pdf-sms batch 42');
      const m2 = makeMission('m2', 'fire-pdf-sms batch 43');
      const result = checkParallelFireBlock(m2);
      expect(result.blocked).toBe(true);
      if (result.blocked) {
        expect(result.patternSource).toBe('fire-pdf-sms');
      }
    });

    it('blocks when another running task matches "sms outreach"', () => {
      makeMission('m1', 'SMS outreach wave 1');
      const m2 = makeMission('m2', 'SMS outreach wave 2');
      const result = checkParallelFireBlock(m2);
      expect(result.blocked).toBe(true);
      if (result.blocked) {
        expect(result.patternSource).toBe('sms outreach');
      }
    });

    it('is case-insensitive', () => {
      makeMission('m1', 'FIRE 3000 CAMPAIGN');
      const m2 = makeMission('m2', 'fire 3000 campaign');
      const result = checkParallelFireBlock(m2);
      expect(result.blocked).toBe(true);
    });
  });

  // ── Cross-agent isolation ────────────────────────────────────────

  describe('agent isolation', () => {
    it('does not block across different agents', () => {
      // Task on comms agent
      makeMission('m1', 'Fire 3000 campaign', 'comms');

      // Task on research agent (different agent)
      const m2 = makeMission('m2', 'Fire 3000 campaign', 'research');
      const result = checkParallelFireBlock(m2);
      expect(result.blocked).toBe(false);
    });
  });

  // ── Staleness (60-min window) ────────────────────────────────────

  describe('staleness window', () => {
    it('blocks when existing task started within the 60-min window', () => {
      // Both tasks are claimed "now", well within the 60-min window
      makeMission('m1', 'Fire 3000 campaign');
      const m2 = makeMission('m2', 'Fire 3000 campaign retry');
      const result = checkParallelFireBlock(m2);
      expect(result.blocked).toBe(true);
    });
  });

  // ── enforceParallelFireBlock (convenience wrapper) ───────────────

  describe('enforceParallelFireBlock', () => {
    it('returns null when task is clear', () => {
      const m = makeMission('m1', 'Run daily health check');
      const reason = enforceParallelFireBlock(m);
      expect(reason).toBeNull();
    });

    it('returns reason string and marks task failed when blocked', () => {
      makeMission('m1', 'Fire 3000 campaign');
      const m2 = makeMission('m2', 'Fire remaining campaign retry');

      const reason = enforceParallelFireBlock(m2);
      expect(reason).not.toBeNull();
      expect(reason).toContain('parallel-fire-block');

      // Verify the task was marked as failed in the DB
      const updated = getMissionTask('m2');
      expect(updated?.status).toBe('failed');
      expect(updated?.error).toContain('parallel-fire-block');
    });

    it('does not mark the clear task as failed', () => {
      const m = makeMission('m1', 'Run health check');
      enforceParallelFireBlock(m);
      const updated = getMissionTask('m1');
      expect(updated?.status).toBe('running');
    });
  });

  // ── Pattern edge cases ───────────────────────────────────────────

  describe('pattern edge cases', () => {
    it('requires "fire" AND one of "3000/3,000/campaign" for campaign-fire pattern', () => {
      // "fire" alone without the secondary term should not match
      // The regex is: fire.*(3000|3,000|campaign) -- "fire" alone won't match
      makeMission('m1', 'Fire the laser');
      const m2 = makeMission('m2', 'Fire another laser');
      const result = checkParallelFireBlock(m2);
      expect(result.blocked).toBe(false);
    });

    it('does not cross-match different pattern sources', () => {
      // m1 matches "fire-pdf-sms"
      makeMission('m1', 'fire-pdf-sms batch 1');
      // m2 matches "sms outreach" (different pattern)
      const m2 = makeMission('m2', 'SMS outreach wave 1');
      const result = checkParallelFireBlock(m2);
      // Different pattern sources, should NOT block
      expect(result.blocked).toBe(false);
    });
  });
});
