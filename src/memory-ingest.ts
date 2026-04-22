import { generateContent, parseJsonResponse } from './gemini.js';
import { cosineSimilarity, embedText } from './embeddings.js';
import { getMemoriesWithEmbeddings, saveStructuredMemoryAtomic } from './db.js';
import { logger } from './logger.js';
import { appendFileSync, existsSync } from 'fs';
import { join } from 'path';

// Callback for notifying when a high-importance memory is created.
// Set by bot.ts to send a Telegram notification.
let onHighImportanceMemory: ((memoryId: number, summary: string, importance: number) => void) | null = null;

export function setHighImportanceCallback(cb: (memoryId: number, summary: string, importance: number) => void): void {
  onHighImportanceMemory = cb;
}

interface ExtractionResult {
  summary: string;
  entities: string[];
  topics: string[];
  importance: number;
  type?: 'memory' | 'client_action';
  client_slug?: string;
}

// Base path for client ACTION_PLAN.md files
const CLIENTS_BASE = join(process.env.HOME || '/Users/agent', 'Vault', 'Clients');

const EXTRACTION_PROMPT = `You are a memory extraction agent. Given a conversation exchange between a user and their AI assistant, decide what to do with the information.

There are THREE possible outcomes:

1. SKIP (return {"skip": true}) — most exchanges should be skipped.
2. MEMORY (return {"type": "memory", ...}) — a standing rule about how the assistant should behave.
3. CLIENT ACTION (return {"type": "client_action", ...}) — a strategy, decision, or action item for a specific client project.

## SKIP if:
- The message is just an acknowledgment (ok, yes, no, got it, thanks, send it, do it)
- It's a command with no lasting context (/chatid, /help, checkpoint, convolife, etc)
- It's ephemeral task execution (send this email, check my calendar, read this message, draft a response, move these emails, fill out this form)
- The content is only relevant to this exact moment or this session
- It's a greeting or small talk with no substance
- It's a one-off action request like "shorten that", "generate 3 ideas", "look up X", "draft a reply"
- It's a correction of a typo or minor instruction adjustment
- It's asking for information or a status check ("how much did we make", "what's trending", "what time is it")
- The assistant is SUMMARIZING what it just did ("I sent the messages", "Here's what I moved", "Done, here's your inbox")
- The assistant is SUMMARIZING the session or recapping prior conversation
- It's form-filling, application steps, or draft iteration
- It describes what the assistant sent/did/moved/drafted for the user (task logs)
- The exchange is about a specific person's one-time message or request that won't recur

## MEMORY if the exchange reveals:
- User preferences or habits that apply GOING FORWARD across all projects
- Corrections to the assistant's behavior (feedback on approach)
- Business rules or workflows that are STANDING RULES for the assistant
- Recurring patterns or routines
- Technical preferences or architectural decisions
- How the assistant should operate (not what a client project should do)

Return: {"skip": false, "type": "memory", "summary": "...", "entities": [], "topics": [], "importance": 0.0-1.0}

## CLIENT ACTION if the exchange reveals:
- A strategy, positioning decision, or marketing approach for a specific client/project
- A campaign idea, PR tactic, or content plan for a client
- A key stakeholder, contact, or relationship relevant to a client project
- A decision about how a specific product should be marketed or positioned
- An action item or next step for a client project

Return: {"skip": false, "type": "client_action", "client_slug": "slug", "summary": "...", "entities": [], "topics": []}

Known client slugs: vel-msgp (Velluto Health / MySpecialistGP / ADHD platform), tourismtribe (Tourism Tribe / TT platform), callubri, clandulla-cottages, club-boutique-hotel, country-mile-escape, dlk-advisory, dubbo-region, koe-tc, lakestclair, lonsdale-palms, luxurykimberley, mrps, parktours, rocks-walking-tours, visitagnes1770, 1770larctours.com.au.

If you can't determine the client slug, use "unknown".

Importance guide (memory only):
- 0.8-1.0: Core identity, strong preferences, critical business rules
- 0.5-0.7: Useful context, standing decisions, moderate preferences
- 0.3-0.4: Borderline. If in doubt, skip.

User message: {USER_MESSAGE}
Assistant response: {ASSISTANT_RESPONSE}`;

/**
 * Analyze a conversation turn and extract structured memory if warranted.
 * Called async (fire-and-forget) after the assistant responds.
 * Returns true if a memory was saved, false if skipped.
 */
export async function ingestConversationTurn(
  chatId: string,
  userMessage: string,
  assistantResponse: string,
  agentId = 'main',
): Promise<boolean> {
  // Hard filter: skip very short messages and commands
  if (userMessage.length <= 15 || userMessage.startsWith('/')) return false;

  try {
    const prompt = EXTRACTION_PROMPT
      .replace('{USER_MESSAGE}', userMessage.slice(0, 2000))
      .replace('{ASSISTANT_RESPONSE}', assistantResponse.slice(0, 2000));

    const raw = await generateContent(prompt);
    const result = parseJsonResponse<ExtractionResult & { skip?: boolean }>(raw);

    if (!result || result.skip) return false;

    // Validate required fields
    if (!result.summary) {
      logger.warn({ result }, 'Gemini extraction missing summary');
      return false;
    }

    // Route client actions to ACTION_PLAN.md
    if (result.type === 'client_action') {
      const slug = result.client_slug || 'unknown';
      const actionPlanPath = join(CLIENTS_BASE, slug, 'ACTION_PLAN.md');

      if (slug === 'unknown' || !existsSync(actionPlanPath)) {
        logger.warn({ slug, summary: result.summary.slice(0, 80) }, 'Client action for unknown/missing client, skipping');
        return false;
      }

      const today = new Date().toISOString().slice(0, 10);
      const entry = `\n| ${today} | Auto | ${result.summary} |`;

      try {
        appendFileSync(actionPlanPath, entry, 'utf-8');
        logger.info(
          { slug, summary: result.summary.slice(0, 80) },
          'Client action appended to ACTION_PLAN.md',
        );
      } catch (writeErr) {
        logger.error({ err: writeErr, slug }, 'Failed to append client action');
      }
      return true;
    }

    // Memory path: validate importance
    if (typeof result.importance !== 'number') {
      logger.warn({ result }, 'Gemini extraction missing importance for memory');
      return false;
    }

    // Hard filter: only save memories with meaningful importance.
    if (result.importance < 0.5) return false;

    // Clamp importance to valid range
    const importance = Math.max(0, Math.min(1, result.importance));

    // Generate embedding early so we can check for duplicates before saving
    let embedding: number[] = [];
    try {
      const embeddingText = `${result.summary} ${(result.entities ?? []).join(' ')} ${(result.topics ?? []).join(' ')}`;
      embedding = await embedText(embeddingText);
    } catch (embErr) {
      logger.warn({ err: embErr }, 'Failed to generate embedding for duplicate check');
    }

    // Duplicate detection: skip if a very similar memory already exists
    if (embedding.length > 0) {
      const existing = getMemoriesWithEmbeddings(chatId, agentId);
      for (const mem of existing) {
        const sim = cosineSimilarity(embedding, mem.embedding);
        if (sim > 0.85) {
          logger.debug(
            { similarity: sim.toFixed(3), existingId: mem.id, newSummary: result.summary.slice(0, 60) },
            'Skipping duplicate memory',
          );
          return false;
        }
      }
    }

    const memoryId = saveStructuredMemoryAtomic(
      chatId,
      userMessage,
      result.summary,
      result.entities ?? [],
      result.topics ?? [],
      importance,
      embedding,
      'conversation',
      agentId,
    );

    // Notify on high-importance memories so the user can pin them
    if (importance >= 0.8 && onHighImportanceMemory) {
      try { onHighImportanceMemory(memoryId, result.summary, importance); } catch { /* non-fatal */ }
    }

    logger.info(
      { chatId, importance, memoryId, topics: result.topics, summary: result.summary.slice(0, 80) },
      'Memory ingested',
    );
    return true;
  } catch (err) {
    // Gemini failure should never block the bot
    logger.error({ err }, 'Memory ingestion failed (Gemini)');
    return false;
  }
}
