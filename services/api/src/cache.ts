/**
 * P3: tiny TTL cache. Always backed by an in-process Map; when REDIS_URL is set
 * a Redis client is loaded through a dynamic import so the build never requires it.
 */

type Entry = { value: string; expiresAt: number };

const memory = new Map<string, Entry>();
export const DEFAULT_TTL_MS = 45_000;
const MAX_ENTRIES = 2000;

type RedisLike = {
  get(key: string): Promise<string | null>;
  set(key: string, value: string, mode: string, ttlSeconds: number): Promise<unknown>;
  keys(pattern: string): Promise<string[]>;
  del(keys: string[]): Promise<number>;
  quit(): Promise<unknown>;
};

let redis: RedisLike | null = null;
let redisState: 'idle' | 'loading' | 'ready' | 'failed' | 'disabled' = 'idle';

async function getRedis(): Promise<RedisLike | null> {
  const url = process.env.REDIS_URL;
  if (!url) { redisState = 'disabled'; return null; }
  if (redisState === 'ready') return redis;
  if (redisState === 'failed' || redisState === 'disabled') return null;
  redisState = 'loading';
  try {
    const moduleName = 'ioredis';
    const mod = (await import(moduleName)) as { default?: new (url: string, opts?: unknown) => RedisLike };
    const Ctor = mod.default;
    if (typeof Ctor !== 'function') throw new Error('ioredis constructor unavailable');
    redis = new Ctor(url, { maxRetriesPerRequest: 1, lazyConnect: false });
    redisState = 'ready';
  } catch (error) {
    console.error('cache: redis unavailable, using memory only', error instanceof Error ? error.message : error);
    redis = null;
    redisState = 'failed';
  }
  return redis;
}

function sweep(): void {
  const now = Date.now();
  for (const [key, entry] of memory) if (entry.expiresAt <= now) memory.delete(key);
  if (memory.size > MAX_ENTRIES) {
    // Drop the oldest quarter — entries are cheap and rebuilt on the next read.
    const extra = memory.size - Math.floor(MAX_ENTRIES * 0.75);
    let removed = 0;
    for (const key of memory.keys()) {
      if (removed >= extra) break;
      memory.delete(key);
      removed++;
    }
  }
}

export async function cacheGet<T>(key: string): Promise<T | null> {
  const hit = memory.get(key);
  if (hit) {
    if (hit.expiresAt > Date.now()) {
      try { return JSON.parse(hit.value) as T; } catch { memory.delete(key); }
    } else memory.delete(key);
  }
  const client = await getRedis();
  if (client) {
    try {
      const raw = await client.get(key);
      if (raw != null) {
        memory.set(key, { value: raw, expiresAt: Date.now() + DEFAULT_TTL_MS });
        return JSON.parse(raw) as T;
      }
    } catch (error) { console.error('cache get failed', error instanceof Error ? error.message : error); }
  }
  return null;
}

export async function cacheSet(key: string, value: unknown, ttlMs: number = DEFAULT_TTL_MS): Promise<void> {
  let raw: string;
  try { raw = JSON.stringify(value ?? null); } catch { return; }
  sweep();
  memory.set(key, { value: raw, expiresAt: Date.now() + Math.max(0, ttlMs) });
  const client = await getRedis();
  if (client) {
    try { await client.set(key, raw, 'EX', Math.max(1, Math.ceil(ttlMs / 1000))); }
    catch (error) { console.error('cache set failed', error instanceof Error ? error.message : error); }
  }
}

/** Drops every entry (memory and, best effort, Redis) whose key starts with the given prefix(es). */
export async function cacheInvalidate(prefixes: string | string[]): Promise<void> {
  const list = Array.isArray(prefixes) ? prefixes : [prefixes];
  for (const prefix of list) {
    for (const key of [...memory.keys()]) if (key.startsWith(prefix)) memory.delete(key);
    const client = await getRedis();
    if (client) {
      try {
        const keys = await client.keys(`${prefix}*`);
        if (keys.length) await client.del(keys);
      } catch (error) { console.error('cache invalidate failed', error instanceof Error ? error.message : error); }
    }
  }
}

/** Test helper: wipe the in-memory store without touching Redis. */
export function cacheClearMemory(): void { memory.clear(); }
export function cacheSize(): number { return memory.size; }
export function cacheBackend(): 'memory' | 'redis' | 'failed' {
  if (redisState === 'ready') return 'redis';
  if (redisState === 'failed') return 'failed';
  return 'memory';
}
