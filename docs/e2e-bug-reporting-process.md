# E2E Bug Reporting Process Before Client Deploy

Linear: AI-7151

Use this checklist before any client-facing deploy, handoff, or review link. The goal is not just to run E2E tests; the goal is to leave a bug report that another agent or human can reproduce without asking follow-up questions.

## When this process is required

Run this process for any change that affects:

- client-visible UI, onboarding, billing, auth, upload, checkout, forms, or dashboards
- production data writes, integrations, webhooks, or automations
- mobile/web release candidates, app-store builds, extension builds, or client review environments
- regressions reported by a client or found during launch QA

Do not mark a client deploy as ready until the E2E report has either zero open blockers or explicitly named accepted risks.

## Required agent workflow

1. **State the test target**
   - repo, branch, commit SHA
   - environment URL or local command
   - account/role tested, using placeholder names instead of secrets
   - browser/device/viewport or simulator version

2. **Run the critical user paths**
   - happy path from landing/login through the core action
   - at least one failure/edge path for the changed area
   - mobile viewport when the UI is client-facing
   - auth/session refresh when the flow depends on identity

3. **Capture evidence**
   - command output for build/typecheck/test
   - screenshots or video for UI paths when available
   - network/API response evidence for integration bugs
   - exact error text and console logs for failures

4. **Write bugs as reproducible reports**
   Every bug must include:
   - title with severity prefix: `P0`, `P1`, `P2`, or `P3`
   - expected behavior
   - actual behavior
   - exact reproduction steps
   - environment and commit tested
   - evidence path or URL
   - suspected owner/file when reasonably inferable
   - deploy decision: `blocks deploy`, `safe with follow-up`, or `informational`

5. **Post the final E2E report**
   - attach/report in Linear before deploy
   - link any created bug issues
   - summarize pass/fail and remaining blockers
   - only move the deploy issue forward when blockers are resolved or explicitly accepted by a human

## Severity definitions

| Severity | Blocks deploy? | Definition |
| --- | --- | --- |
| P0 | Yes | Data loss, security/privacy exposure, payment failure, app cannot launch, or core flow unusable |
| P1 | Yes | Major client-promised path broken, no acceptable workaround, or release-store submission blocked |
| P2 | Usually | Important UX/API issue with a workaround or limited blast radius |
| P3 | No | Cosmetic, copy, minor layout, low-risk observability, or documentation gap |

## E2E report template

```markdown
# E2E Report — <project/feature> — <YYYY-MM-DD>

Linear: <AI-NNNN>
Repo/branch/SHA: <repo> / <branch> / <sha>
Environment: <url or local command>
Tester: <agent name>
Device/browser: <browser, viewport, OS/simulator>
Account/role: <role only; no secrets>

## Verdict

PASS | FAIL | BLOCKED

Deploy decision: ready | blocked | safe with accepted risks

## Commands run

- `<command>` — PASS/FAIL

## User paths tested

- [ ] <path 1> — PASS/FAIL — evidence: <path/url>
- [ ] <path 2> — PASS/FAIL — evidence: <path/url>
- [ ] <edge/failure path> — PASS/FAIL — evidence: <path/url>

## Bugs found

### P1 — <short title>

Expected:
Actual:
Steps to reproduce:
Environment/commit:
Evidence:
Suspected owner/file:
Deploy decision: blocks deploy

## Open risks / follow-ups

- <risk or none>
```

## Linear handoff rules

- If any P0/P1 remains open, comment `Blocked at E2E: <reason>, stopping for human review.` and keep the issue out of Done.
- If only P2/P3 issues remain, create/link follow-up Linear issues and state why deploy is still safe.
- If no bugs are found, comment with the E2E report summary, evidence links, and tested commit before moving the issue to Done/In Review.

## Minimum evidence bar

A report is incomplete if it only says “tested” or “works.” It must include enough detail for a fresh agent to rerun the same path and reach the same result.
