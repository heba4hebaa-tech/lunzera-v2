import { Router } from 'express';
import type { NextFunction, Request, Response } from 'express';

/**
 * P5: in-memory request metrics — counters plus approximate p50/p95 latency,
 * served by GET /api/metrics (admin only).
 */

const MAX_SAMPLES = 500;

type Metrics = {
  startedAt: string;
  requests: number;
  errors: number;
  byStatus: Record<string, number>;
  durations: number[];
  topPaths: Record<string, number>;
};

const metrics: Metrics = {
  startedAt: new Date().toISOString(),
  requests: 0,
  errors: 0,
  byStatus: {},
  durations: [],
  topPaths: {},
};

export function metricsMiddleware(req: Request, res: Response, next: NextFunction): void {
  const started = Date.now();
  res.on('finish', () => {
    metrics.requests++;
    const bucket = `${Math.floor(res.statusCode / 100)}xx`;
    metrics.byStatus[bucket] = (metrics.byStatus[bucket] || 0) + 1;
    if (res.statusCode >= 500) metrics.errors++;
    metrics.durations.push(Date.now() - started);
    if (metrics.durations.length > MAX_SAMPLES) metrics.durations.splice(0, metrics.durations.length - MAX_SAMPLES);
    const path = req.path.split('?')[0];
    metrics.topPaths[path] = (metrics.topPaths[path] || 0) + 1;
    const keys = Object.keys(metrics.topPaths);
    if (keys.length > 50) delete metrics.topPaths[keys[0]];
  });
  next();
}

function percentile(sorted: number[], p: number): number {
  if (!sorted.length) return 0;
  const idx = Math.min(sorted.length - 1, Math.max(0, Math.ceil((p / 100) * sorted.length) - 1));
  return sorted[idx];
}

export function getMetricsSnapshot(): Record<string, unknown> {
  const sorted = [...metrics.durations].sort((a, b) => a - b);
  return {
    startedAt: metrics.startedAt,
    uptimeSeconds: Math.round(process.uptime()),
    requests: metrics.requests,
    errors: metrics.errors,
    byStatus: metrics.byStatus,
    latencyMs: {
      samples: sorted.length,
      p50: percentile(sorted, 50),
      p95: percentile(sorted, 95),
      max: sorted.length ? sorted[sorted.length - 1] : 0,
    },
    topPaths: Object.entries(metrics.topPaths).sort((a, b) => b[1] - a[1]).slice(0, 10).map(([path, count]) => ({ path, count })),
    memoryRssBytes: process.memoryUsage().rss,
  };
}

/** P5: optional Sentry — dynamic import so the dependency stays optional. */
export async function initSentry(): Promise<boolean> {
  const dsn = process.env.SENTRY_DSN;
  if (!dsn) return false;
  try {
    const moduleName = '@sentry/node';
    const mod = (await import(moduleName)) as { init?: (opts: unknown) => void; default?: { init?: (opts: unknown) => void } };
    const init = mod.init || mod.default?.init;
    if (typeof init !== 'function') return false;
    init({ dsn, tracesSampleRate: 0.1 });
    return true;
  } catch (error) {
    console.error('sentry init skipped', error instanceof Error ? error.message : error);
    return false;
  }
}

/** P5: GET /api/metrics — admin-only snapshot. */
export const metricsRouter: Router = Router().get(
  '/metrics',
  (req: Request, res: Response, next: NextFunction): void => {
    // Lazy-require auth to avoid a cycle at module load time.
    Promise.resolve()
      .then(async () => {
        const { requireAuth, requireAdmin } = await import('./auth');
        await new Promise<void>((resolve, reject) => {
          requireAuth(req, res, (err?: unknown) => (err ? reject(err) : resolve()));
        });
        await new Promise<void>((resolve, reject) => {
          requireAdmin(req, res, (err?: unknown) => (err ? reject(err) : resolve()));
        });
        res.json({ success: true, metrics: getMetricsSnapshot() });
      })
      .catch(next);
  },
);

