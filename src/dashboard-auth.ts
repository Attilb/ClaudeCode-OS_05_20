import fs from 'fs';
import path from 'path';
import crypto from 'crypto';
import type { Context } from 'hono';
import { getCookie, setCookie, deleteCookie } from 'hono/cookie';
import { CLAUDECLAW_CONFIG, DASHBOARD_TOKEN } from './config.js';
import { logger } from './logger.js';

// ── Identity types ───────────────────────────────────────────────────────

export interface Identity { id: string; name: string; }

interface TokenEntry {
  id: string;
  token: string;
  name?: string;
}

interface UserRecord {
  id: string;
  name: string;
  email: string;
  // scrypt-based password hash. Format: "scrypt:N:saltHex:hashHex".
  passwordHash: string;
  // Set on first creation; force-change-password on first login.
  mustChangePassword?: boolean;
  // ISO timestamps for audit
  createdAt: string;
  passwordChangedAt: string;
  lastLoginAt?: string;
}

interface SessionRecord {
  id: string;            // session id, random 32-byte hex
  userId: string;        // ties to UserRecord.id
  createdAt: number;     // unix seconds
  lastUsedAt: number;
  expiresAt: number;     // 30-day default
  userAgent?: string;
  ip?: string;
}

const TOKENS_FILE   = path.join(CLAUDECLAW_CONFIG, 'dashboard-tokens.json');
const USERS_FILE    = path.join(CLAUDECLAW_CONFIG, 'users.json');
const SESSIONS_FILE = path.join(CLAUDECLAW_CONFIG, 'sessions.json');

const SESSION_TTL_SECONDS = 30 * 24 * 60 * 60; // 30 days
const SCRYPT_KEYLEN = 64;
// N=2^14 (16384) → ~16 MB scrypt memory, under Node's default 32 MB cap.
// Plenty strong for a small-user dashboard. Bump higher only if maxmem also.
const SCRYPT_N = 2 ** 14;
const SCRYPT_MAXMEM = 64 * 1024 * 1024; // 64 MB ceiling, comfortable headroom

// ── Token-based identity (legacy, kept for URL bookmark compatibility) ─

let tokenCache: { tokens: Map<string, Identity>; mtimeMs: number } | null = null;

function loadTokens(): Map<string, Identity> {
  let st: fs.Stats | null = null;
  try { st = fs.statSync(TOKENS_FILE); } catch { /* optional */ }
  if (tokenCache && st && tokenCache.mtimeMs === st.mtimeMs) return tokenCache.tokens;
  if (tokenCache && !st && tokenCache.mtimeMs === 0) return tokenCache.tokens;

  const tokens = new Map<string, Identity>();
  if (DASHBOARD_TOKEN) tokens.set(DASHBOARD_TOKEN, { id: 'dwight', name: 'Dwight' });

  if (st) {
    try {
      const raw = JSON.parse(fs.readFileSync(TOKENS_FILE, 'utf-8')) as TokenEntry[];
      if (Array.isArray(raw)) {
        for (const e of raw) {
          if (typeof e?.token === 'string' && e.token && typeof e?.id === 'string' && e.id) {
            tokens.set(e.token, { id: e.id, name: typeof e.name === 'string' && e.name ? e.name : e.id });
          }
        }
      }
    } catch (err) {
      logger.warn({ err, path: TOKENS_FILE }, 'dashboard-tokens.json malformed, ignoring');
    }
  }
  tokenCache = { tokens, mtimeMs: st?.mtimeMs ?? 0 };
  return tokens;
}

export function isAuthorizedToken(token: string | undefined | null): boolean {
  if (!token) return false;
  return loadTokens().has(token);
}

export function identityForToken(token: string | undefined | null): Identity | null {
  if (!token) return null;
  return loadTokens().get(token) ?? null;
}

// ── User store (email + password) ────────────────────────────────────────

function readJsonSafe<T>(file: string, fallback: T): T {
  try {
    if (!fs.existsSync(file)) return fallback;
    return JSON.parse(fs.readFileSync(file, 'utf-8')) as T;
  } catch (err) {
    logger.warn({ err, file }, 'readJsonSafe: malformed file, using fallback');
    return fallback;
  }
}

function writeJsonAtomic(file: string, data: unknown): void {
  const tmp = file + '.tmp';
  fs.writeFileSync(tmp, JSON.stringify(data, null, 2), { mode: 0o600 });
  fs.renameSync(tmp, file);
}

export function loadUsers(): UserRecord[] {
  return readJsonSafe<UserRecord[]>(USERS_FILE, []);
}

export function saveUsers(users: UserRecord[]): void {
  writeJsonAtomic(USERS_FILE, users);
}

function hashPassword(plain: string): string {
  const salt = crypto.randomBytes(16);
  const hash = crypto.scryptSync(plain, salt, SCRYPT_KEYLEN, { N: SCRYPT_N, maxmem: SCRYPT_MAXMEM });
  return `scrypt:${SCRYPT_N}:${salt.toString('hex')}:${hash.toString('hex')}`;
}

function verifyPassword(plain: string, encoded: string): boolean {
  try {
    const [scheme, nStr, saltHex, hashHex] = encoded.split(':');
    if (scheme !== 'scrypt' || !nStr || !saltHex || !hashHex) return false;
    const N = parseInt(nStr, 10);
    if (!Number.isFinite(N) || N <= 0) return false;
    const salt = Buffer.from(saltHex, 'hex');
    const expected = Buffer.from(hashHex, 'hex');
    const computed = crypto.scryptSync(plain, salt, expected.length, { N, maxmem: SCRYPT_MAXMEM });
    return crypto.timingSafeEqual(computed, expected);
  } catch {
    return false;
  }
}

/**
 * Bootstrap users.json from dashboard-tokens.json on first server start.
 * Generates a random temporary password for each, prints to logs ONCE so
 * Dwight can share with Nichole. Idempotent — skips if users.json exists.
 */
export function bootstrapUsersFromTokensIfMissing(): { created: Array<{id: string; email: string; tempPassword: string}> } {
  if (fs.existsSync(USERS_FILE)) return { created: [] };

  const created: Array<{id: string; email: string; tempPassword: string}> = [];
  const users: UserRecord[] = [];
  const now = new Date().toISOString();

  // Always include Dwight from the DASHBOARD_TOKEN env. Default email/password
  // — Dwight changes both on first login.
  if (DASHBOARD_TOKEN) {
    const temp = crypto.randomBytes(9).toString('base64').replace(/[/+=]/g, '').slice(0, 12);
    users.push({
      id: 'dwight',
      name: 'Dwight',
      email: 'dwight@thelandmule.com',
      passwordHash: hashPassword(temp),
      mustChangePassword: true,
      createdAt: now,
      passwordChangedAt: now,
    });
    created.push({ id: 'dwight', email: 'dwight@thelandmule.com', tempPassword: temp });
  }

  // Migrate additional users from dashboard-tokens.json
  const tokens = readJsonSafe<TokenEntry[]>(TOKENS_FILE, []);
  for (const t of tokens) {
    if (!t.id || users.find(u => u.id === t.id)) continue;
    const temp = crypto.randomBytes(9).toString('base64').replace(/[/+=]/g, '').slice(0, 12);
    // Email convention: <id>@thelandmule.com — user changes on first login if wrong
    const email = `${t.id}@thelandmule.com`;
    users.push({
      id: t.id,
      name: t.name || t.id,
      email,
      passwordHash: hashPassword(temp),
      mustChangePassword: true,
      createdAt: now,
      passwordChangedAt: now,
    });
    created.push({ id: t.id, email, tempPassword: temp });
  }

  saveUsers(users);
  return { created };
}

export function findUserByEmail(email: string): UserRecord | null {
  const e = (email || '').trim().toLowerCase();
  if (!e) return null;
  return loadUsers().find(u => u.email.toLowerCase() === e) ?? null;
}

export function findUserById(id: string): UserRecord | null {
  if (!id) return null;
  return loadUsers().find(u => u.id === id) ?? null;
}

export function updateUserPassword(userId: string, newPassword: string): boolean {
  const users = loadUsers();
  const idx = users.findIndex(u => u.id === userId);
  if (idx < 0) return false;
  users[idx].passwordHash = hashPassword(newPassword);
  users[idx].passwordChangedAt = new Date().toISOString();
  users[idx].mustChangePassword = false;
  saveUsers(users);
  return true;
}

/**
 * Verify email + password. Returns the user if valid, null otherwise.
 * Uses constant-time compare on the hash.
 */
export function authenticateUser(email: string, password: string): UserRecord | null {
  const user = findUserByEmail(email);
  if (!user) {
    // Throw constant-time computation away to avoid timing oracle on email existence
    crypto.scryptSync(password || ' ', 'no-such-user-fake-salt-1234567890', SCRYPT_KEYLEN, { N: SCRYPT_N, maxmem: SCRYPT_MAXMEM });
    return null;
  }
  if (!verifyPassword(password, user.passwordHash)) return null;
  return user;
}

export function recordLogin(userId: string): void {
  const users = loadUsers();
  const idx = users.findIndex(u => u.id === userId);
  if (idx < 0) return;
  users[idx].lastLoginAt = new Date().toISOString();
  saveUsers(users);
}

// ── Session store (server-side, file-backed) ─────────────────────────────
// File-backed for simplicity. For scale, move to SQLite. Sessions cleared
// on demand or via TTL sweep at server start.

function loadSessions(): Record<string, SessionRecord> {
  return readJsonSafe<Record<string, SessionRecord>>(SESSIONS_FILE, {});
}

function saveSessions(sessions: Record<string, SessionRecord>): void {
  writeJsonAtomic(SESSIONS_FILE, sessions);
}

function sweepExpiredSessions(): void {
  const sessions = loadSessions();
  const now = Math.floor(Date.now() / 1000);
  let changed = false;
  for (const [sid, s] of Object.entries(sessions)) {
    if (s.expiresAt < now) {
      delete sessions[sid];
      changed = true;
    }
  }
  if (changed) saveSessions(sessions);
}

export function createSession(userId: string, opts?: { userAgent?: string; ip?: string }): string {
  sweepExpiredSessions();
  const sid = crypto.randomBytes(32).toString('hex');
  const now = Math.floor(Date.now() / 1000);
  const sessions = loadSessions();
  sessions[sid] = {
    id: sid,
    userId,
    createdAt: now,
    lastUsedAt: now,
    expiresAt: now + SESSION_TTL_SECONDS,
    userAgent: opts?.userAgent,
    ip: opts?.ip,
  };
  saveSessions(sessions);
  return sid;
}

export function getSessionIdentity(sid: string | null | undefined): Identity | null {
  if (!sid) return null;
  const sessions = loadSessions();
  const s = sessions[sid];
  if (!s) return null;
  const now = Math.floor(Date.now() / 1000);
  if (s.expiresAt < now) {
    delete sessions[sid];
    saveSessions(sessions);
    return null;
  }
  // Touch session — extend rolling window
  if (now - s.lastUsedAt > 60) { // throttle writes — don't update on every hit
    s.lastUsedAt = now;
    s.expiresAt = now + SESSION_TTL_SECONDS;
    saveSessions(sessions);
  }
  const user = findUserById(s.userId);
  if (!user) return null;
  return { id: user.id, name: user.name };
}

export function revokeSession(sid: string | null | undefined): void {
  if (!sid) return;
  const sessions = loadSessions();
  if (sessions[sid]) {
    delete sessions[sid];
    saveSessions(sessions);
  }
}

// ── Unified identity resolver: cookie OR token ──────────────────────────

const SESSION_COOKIE_NAME = 'claudeclaw_session';

export function getIdentityFromRequest(c: Context): Identity | null {
  // 1. Session cookie (preferred for new flows)
  const sid = getCookie(c, SESSION_COOKIE_NAME);
  if (sid) {
    const id = getSessionIdentity(sid);
    if (id) return id;
  }
  // 2. Token in query string (legacy bookmark support)
  const token = c.req.query('token');
  if (token) return identityForToken(token);
  return null;
}

export function setSessionCookie(c: Context, sid: string): void {
  setCookie(c, SESSION_COOKIE_NAME, sid, {
    httpOnly: true,
    secure: true,             // HTTPS only — fine since we're on Cloudflare
    sameSite: 'Lax',
    path: '/',
    maxAge: SESSION_TTL_SECONDS,
  });
}

export function clearSessionCookie(c: Context): void {
  deleteCookie(c, SESSION_COOKIE_NAME, { path: '/' });
}

export function getSessionCookie(c: Context): string | null {
  return getCookie(c, SESSION_COOKIE_NAME) ?? null;
}
