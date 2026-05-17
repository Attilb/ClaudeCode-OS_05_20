/**
 * Phase 3 Enforcement Layer 2 — Classifier hook before send.
 *
 * After an agent generates a response, validate it against per-agent rules
 * BEFORE the user sees it. If validation fails, the response is flagged
 * (and optionally retried in a future revision). Catches CONTENT-level drift
 * that Layer 1 (tool scoping) cannot — e.g. agent uses Browser-Harness as
 * required but invents numbers, or skips the lower-quartile rule.
 *
 * Per-agent activation: set `validation_classifier: true` in agent.yaml.
 * Per-agent rules: write `agents/<id>/validation-prompt.md`.
 */

import fs from 'fs';
import path from 'path';
import { generateContent, parseJsonResponse } from './gemini.js';
import { logger } from './logger.js';
import { resolveAgentDir } from './agent-config.js';

export interface ValidationResult {
  valid: boolean;
  /** Empty when valid:true. When valid:false, lists rule violations
   *  (e.g. ["did not cite Land Insights or Zillow", "missing lower-quartile pricing"]). */
  reasons: string[];
  /** True when the agent's reply is not subject to validation (e.g. asked a clarifying
   *  question, answered an unrelated query). When skipped:true, treat as valid:true. */
  skipped?: boolean;
}

const DEFAULT_PROMPT_TEMPLATE = `You are a strict validator for an AI agent's reply. Return ONLY JSON, no prose.

Schema: {"valid": boolean, "reasons": string[], "skipped": boolean}

Set "skipped": true when the agent's reply is NOT subject to the rules below
(e.g. it asked a clarifying question, declined the task, or gave a routine status
update unrelated to the rules). When skipped is true, valid must also be true and
reasons must be empty.

Set "skipped": false and apply the rules when the agent attempted to do the work
the rules cover. Rules are below.

---
RULES (per-agent, loaded from agents/<id>/validation-prompt.md):
%RULES%
---

USER MESSAGE:
%USER_MESSAGE%

---

AGENT REPLY (to validate):
%AGENT_REPLY%

---

Return JSON only.`;

/**
 * Run the classifier on an agent reply. Returns {valid, reasons, skipped}.
 * On any error (Gemini down, no key, prompt missing) returns {valid:true,
 * skipped:true, reasons:["classifier unavailable: <err>"]} — fail-open so
 * a Gemini outage doesn't block the bot. The unavailable-state is logged.
 */
export async function validateAgentReply(
  agentId: string,
  userMessage: string,
  agentReply: string,
): Promise<ValidationResult> {
  // Skip empty replies — nothing to validate.
  if (!agentReply || agentReply.trim().length === 0) {
    return { valid: true, reasons: [], skipped: true };
  }

  let rules: string;
  try {
    const agentDir = resolveAgentDir(agentId);
    const promptPath = path.join(agentDir, 'validation-prompt.md');
    rules = fs.readFileSync(promptPath, 'utf-8').trim();
    if (!rules) throw new Error('validation-prompt.md is empty');
  } catch (err) {
    logger.warn({ agentId, err: err instanceof Error ? err.message : err }, 'No validation-prompt.md — skipping classifier');
    return { valid: true, reasons: ['no validation-prompt.md'], skipped: true };
  }

  const prompt = DEFAULT_PROMPT_TEMPLATE
    .replace('%RULES%', rules)
    .replace('%USER_MESSAGE%', userMessage.slice(0, 4000))
    .replace('%AGENT_REPLY%', agentReply.slice(0, 8000));

  let raw: string;
  try {
    // gemini-2.5-flash-lite has separate free-tier quota from gemini-2.0-flash
    // (which Google returned 429 limit:0 on for this project, even though
    // the key is valid — appears to be a per-model quota allocation quirk).
    raw = await generateContent(prompt, 'gemini-2.5-flash-lite');
  } catch (err) {
    logger.warn({ agentId, err: err instanceof Error ? err.message : err }, 'Classifier Gemini call failed — failing open');
    return { valid: true, reasons: ['classifier unavailable'], skipped: true };
  }

  const parsed = parseJsonResponse<ValidationResult>(raw);
  if (!parsed) {
    logger.warn({ agentId, raw: raw.slice(0, 200) }, 'Classifier returned non-JSON — failing open');
    return { valid: true, reasons: ['classifier returned non-JSON'], skipped: true };
  }

  // Defensive: ensure the shape is what we expect.
  if (typeof parsed.valid !== 'boolean') {
    return { valid: true, reasons: ['classifier shape invalid'], skipped: true };
  }
  parsed.reasons = Array.isArray(parsed.reasons) ? parsed.reasons : [];
  parsed.skipped = !!parsed.skipped;

  logger.info(
    { agentId, valid: parsed.valid, skipped: parsed.skipped, reasonsCount: parsed.reasons.length },
    'Classifier ran',
  );

  return parsed;
}
