import express from 'express';
import { randomUUID } from 'node:crypto';
import cors from 'cors';
import helmet from 'helmet';
import authRoutes from './routes.auth';
import socialAuthRoutes from './routes.socialauth';
import storeRoutes from './routes.stores';
import colorRoutes from './routes.colors';
import catalogRoutes from './routes.catalog';
import commerceRoutes from './routes.commerce';
import adminRoutes from './routes.admin';
import backupRoutes from './routes.backups';
import deliveryRoutes from './routes.delivery';
import chatRoutes from './routes.chat';
import metaRoutes from './routes.meta';
import whatsappRoutes from './routes.whatsapp';
import instagramRoutes from './routes.instagram';
import mediaRoutes from './routes.media';
import designRoutes from './routes.design';
import assistantRoutes from './routes.assistant';
import socialRoutes from './routes.social';
import marketingRoutes from './routes.marketing';
import crmRoutes from './routes.crm';
import featureRoutes from './routes.features';
import packRoutes from './routes.pack';
import pack2Routes from './routes.pack2';
import { recordWebhookHit } from './batch3';
import { config } from './config';
import { pool } from './db';

export function createApp() {
  const app = express();
  app.disable('x-powered-by');
  app.use((req, res, next) => {
    const requestId = randomUUID();
    res.setHeader('X-Request-Id', requestId);
    (req as express.Request & { requestId?: string }).requestId = requestId;
    next();
  });
  app.use(helmet({ crossOriginResourcePolicy: { policy: 'cross-origin' } }));
  app.use(cors({ origin: config.corsOrigin.split(',').map((v) => v.trim()) }));
  const standardJson = express.json({ limit: '1mb', verify: (req, _res, buffer) => {
    // body-parser types `req` as http.IncomingMessage, which has no originalUrl.
    const originalUrl = (req as express.Request).originalUrl ?? '';
    if (originalUrl.startsWith('/api/meta/webhook') || originalUrl.startsWith('/api/whatsapp/webhook') || originalUrl.startsWith('/api/instagram/webhook')) {
      (req as typeof req & { rawBody?: Buffer }).rawBody = Buffer.from(buffer);
    }
  } });
  // Base64 image uploads (admin product media and customer review photos) are
  // much larger than regular JSON bodies: the routes accept up to 4 MB / 2 MB
  // decoded, which becomes ~5.4 MB / ~2.7 MB once base64-encoded. Keep the 1 MB
  // limit everywhere else and only relax it on the two upload endpoints.
  const uploadJson = express.json({ limit: '8mb' });
  app.use((req, res, next) => {
    const isUpload = req.path === '/api/admin/media/upload' || req.path === '/api/media/upload';
    return (isUpload ? uploadJson : standardJson)(req, res, next);
  });

  // Liveness is process-only; readiness additionally verifies the database.
  app.get('/api/live', (_req, res) => {
    res.json({ success: true, service: 'lunzera-api', status: 'alive' });
  });
  const readiness = async (_req: express.Request, res: express.Response) => {
    try {
      await pool.query('SELECT 1');
      res.json({ success: true, service: 'lunzera-api', status: 'ready', database: 'connected' });
    } catch {
      res.status(503).json({ success: false, service: 'lunzera-api', status: 'not_ready', database: 'unavailable' });
    }
  };
  app.get('/api/ready', readiness);
  // Keep the existing health endpoint for backwards compatibility.
  app.get('/api/health', readiness);

  // Health monitor: remember when each social webhook last delivered a payload.
  app.use((req, _res, next) => {
    const p = req.path;
    const channel = p.startsWith('/api/meta/webhook') ? 'meta'
      : p.startsWith('/api/whatsapp/webhook') ? 'whatsapp'
      : p.startsWith('/api/instagram/webhook') ? 'instagram'
      : null;
    if (channel) void recordWebhookHit(channel);
    next();
  });
  app.use('/api/auth', authRoutes);
  app.use('/api', socialAuthRoutes);
  app.use('/api', storeRoutes);
  app.use('/api', colorRoutes);
  app.use('/api', catalogRoutes);
  app.use('/api', featureRoutes);
  app.use('/api', packRoutes);
  app.use('/api', pack2Routes);
  // Public / per-route-auth routers MUST be registered before the routers
  // below that enforce auth at router level (router.use(requireAuth)), otherwise
  // their public endpoints — design settings, Meta/WhatsApp/Instagram webhooks —
  // are rejected with 401 before ever reaching their handler.
  app.use('/api', metaRoutes);
  app.use('/api', whatsappRoutes);
  app.use('/api', instagramRoutes);
  app.use('/api', designRoutes);
  app.use('/api', commerceRoutes);
  app.use('/api', deliveryRoutes);
  app.use('/api', chatRoutes);
  app.use('/api', mediaRoutes);
  app.use('/api', assistantRoutes);
  app.use('/api', socialRoutes);
  app.use('/api', marketingRoutes);
  app.use('/api', crmRoutes);
  app.use('/api', adminRoutes);
  app.use('/api', backupRoutes);

  app.use((_req, res) => res.status(404).json({ success: false, message: 'المسار غير موجود.' }));
  app.use((error: unknown, req: express.Request & { requestId?: string }, res: express.Response, _next: express.NextFunction) => {
    const requestId = req.requestId || 'unknown';
    const detail = error instanceof Error ? { name: error.name, message: error.message, stack: config.nodeEnv === 'production' ? undefined : error.stack } : { error: String(error) };
    console.error(JSON.stringify({ level: 'error', event: 'api.unhandled_error', requestId, method: req.method, path: req.path, ...detail }));
    res.status(500).json({ success: false, message: 'حدث خطأ داخلي. حاول لاحقاً.', requestId });
  });
  return app;
}
