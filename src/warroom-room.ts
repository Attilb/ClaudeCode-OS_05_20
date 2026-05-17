// Multi-peer War Room room manager. The dashboard's /ws/warroom proxy
// used to be strictly 1:1 (every browser opened its own Pipecat backend).
// This module lets N browsers share ONE Pipecat session with an explicit
// "push-to-talk" mic-lock: only the current holder's audio is forwarded
// upstream. Pipecat's output is fanned out to every peer.
//
// The mic-lock is a force-takeover: whoever presses "Take Mic" gets it,
// the previous holder is silently dropped. This is the right semantic
// for a small trusted team (Dwight + Nichole + OpenClaw) — it avoids
// the awkward "Dwight, can I have the mic?" dance.

import type { WebSocket as WSClient } from 'ws';
import { logger } from './logger.js';
import { WARROOM_PORT } from './config.js';

export interface Peer {
  peerId: string;
  identityId: string;       // 'dwight', 'nichole', 'openclaw-dranos'
  identityName: string;
  ws: WSClient;
  joinedAt: number;
}

interface RoomState {
  pipecat: WSClient | null;
  pipecatReady: boolean;
  pending: (Buffer | ArrayBuffer | string)[];
  peers: Map<string, Peer>;
  micHolderPeerId: string | null;
  micGrantedAt: number;
}

// Bound on the buffered queue used while the backend WS is still opening.
// Generous for real audio bursts (16kHz PCM16 @ ~50fps) during the <1s
// backend open window but small enough to reject abuse.
const MAX_BUFFERED_MESSAGES = 256;
const MAX_BUFFERED_BYTES = 2 * 1024 * 1024;

const DEFAULT_ROOM = 'main';
const rooms = new Map<string, RoomState>();

function getOrCreateRoom(roomId: string): RoomState {
  const existing = rooms.get(roomId);
  if (existing) return existing;
  const room: RoomState = {
    pipecat: null,
    pipecatReady: false,
    pending: [],
    peers: new Map(),
    micHolderPeerId: null,
    micGrantedAt: 0,
  };
  rooms.set(roomId, room);
  return room;
}

function ensurePipecat(room: RoomState, WSCtor: typeof WSClient): void {
  if (room.pipecat) return;
  // eslint-disable-next-line new-cap
  const sock = new (WSCtor as unknown as { new (url: string): WSClient })(`ws://127.0.0.1:${WARROOM_PORT}`);
  room.pipecat = sock;
  sock.on('open', () => {
    room.pipecatReady = true;
    for (const m of room.pending) {
      try { sock.send(m); } catch { /* drop */ }
    }
    room.pending.length = 0;
  });
  sock.on('message', (data: Buffer | ArrayBuffer | string) => {
    for (const p of room.peers.values()) {
      if (p.ws.readyState === 1) {
        try { p.ws.send(data); } catch { /* per-peer failure, ignore */ }
      }
    }
  });
  sock.on('close', () => {
    if (room.pipecat === sock) {
      room.pipecat = null;
      room.pipecatReady = false;
    }
    // Pipecat dropped (e.g. pin-change respawn). Drop every peer so the
    // existing reloadMeetingAfterRespawn flow kicks in and each browser
    // reconnects independently against the fresh Pipecat.
    for (const p of [...room.peers.values()]) {
      try { p.ws.close(1011, 'War Room respawn'); } catch { /* ok */ }
    }
  });
  sock.on('error', (err: Error) => {
    logger.warn({ err }, 'War Room: Pipecat connection error');
  });
}

export function joinRoom(peer: Peer, WSCtor: typeof WSClient, roomId: string = DEFAULT_ROOM): void {
  const room = getOrCreateRoom(roomId);
  room.peers.set(peer.peerId, peer);
  ensurePipecat(room, WSCtor);
  // Auto-grant mic to the first peer in an empty room. Subsequent peers
  // join as observers until they press Take Mic.
  if (!room.micHolderPeerId) {
    room.micHolderPeerId = peer.peerId;
    room.micGrantedAt = Date.now();
  }
}

export function leaveRoom(peerId: string, roomId: string = DEFAULT_ROOM): void {
  const room = rooms.get(roomId);
  if (!room) return;
  room.peers.delete(peerId);
  if (room.micHolderPeerId === peerId) {
    // Auto-pass to whoever's still around. If room is empty, clear holder.
    room.micHolderPeerId = null;
    const next = room.peers.values().next();
    if (!next.done) {
      room.micHolderPeerId = next.value.peerId;
      room.micGrantedAt = Date.now();
    }
  }
  if (room.peers.size === 0) {
    if (room.pipecat) {
      try { room.pipecat.close(); } catch { /* ok */ }
    }
    rooms.delete(roomId);
  }
}

// Force-takeover: whoever asks, gets it. Returns the new holder's name
// so the UI can confirm. Returns null if the peer isn't in the room.
export function takeMic(peerId: string, roomId: string = DEFAULT_ROOM): { ok: boolean; holder?: string } {
  const room = rooms.get(roomId);
  if (!room || !room.peers.has(peerId)) return { ok: false };
  room.micHolderPeerId = peerId;
  room.micGrantedAt = Date.now();
  const me = room.peers.get(peerId);
  return { ok: true, holder: me?.identityName };
}

export function releaseMic(peerId: string, roomId: string = DEFAULT_ROOM): { ok: boolean } {
  const room = rooms.get(roomId);
  if (!room) return { ok: false };
  if (room.micHolderPeerId !== peerId) return { ok: false };
  room.micHolderPeerId = null;
  return { ok: true };
}

export interface RoomSnapshot {
  peers: Array<{ peerId: string; identityId: string; identityName: string; isHolder: boolean }>;
  micHolderPeerId: string | null;
  micHolderName: string | null;
  myself: { peerId: string; isHolder: boolean; isMember: boolean };
}

export function getRoomSnapshot(peerId: string, roomId: string = DEFAULT_ROOM): RoomSnapshot {
  const room = rooms.get(roomId);
  if (!room) {
    return { peers: [], micHolderPeerId: null, micHolderName: null, myself: { peerId, isHolder: false, isMember: false } };
  }
  const holder = room.micHolderPeerId ? room.peers.get(room.micHolderPeerId) : null;
  return {
    peers: [...room.peers.values()].map((p) => ({
      peerId: p.peerId,
      identityId: p.identityId,
      identityName: p.identityName,
      isHolder: p.peerId === room.micHolderPeerId,
    })),
    micHolderPeerId: room.micHolderPeerId,
    micHolderName: holder?.identityName ?? null,
    myself: {
      peerId,
      isHolder: room.micHolderPeerId === peerId,
      isMember: room.peers.has(peerId),
    },
  };
}

export function shouldForwardAudio(peerId: string, roomId: string = DEFAULT_ROOM): boolean {
  const room = rooms.get(roomId);
  if (!room) return false;
  return room.micHolderPeerId === peerId;
}

export function sendToPipecat(data: Buffer | ArrayBuffer | string, roomId: string = DEFAULT_ROOM): void {
  const room = rooms.get(roomId);
  if (!room || !room.pipecat) return;
  if (room.pipecatReady) {
    try { room.pipecat.send(data); } catch { /* drop */ }
    return;
  }
  const size = typeof data === 'string'
    ? Buffer.byteLength(data)
    : (data as Buffer | ArrayBuffer).byteLength ?? 0;
  if (room.pending.length >= MAX_BUFFERED_MESSAGES) return;
  const totalBytes = room.pending.reduce((acc, m) => {
    return acc + (typeof m === 'string' ? Buffer.byteLength(m) : ((m as Buffer | ArrayBuffer).byteLength ?? 0));
  }, 0);
  if (totalBytes + size > MAX_BUFFERED_BYTES) return;
  room.pending.push(data);
}
