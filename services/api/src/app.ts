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
import paymentsRoutes from './routes.payments';
import notificationsRoutes from './routes.notifications';
import analyticsRoutes from './routes.analytics';
import searchRoutes from './routes.search';
import otpRoutes from './routes.otp';
import commerceExtraRoutes from './routes.commerce_extra';
import deliveryExtraRoutes from './routes.delivery_extra';
import purchaseRoutes from './routes.purchase';
import approvalsRoutes from './routes.approvals';
import reportsRoutes from './routes.reports';
import landingRoutes from './routes.landing';
import invoiceRoutes from './routes.invoice';
import whatsappOrderRoutes from './routes.whatsapp_order';
import { recordWebhookHit } from './batch3';
import { config } from './config';
import { pool } from './db';
import { metricsMiddleware, metricsRouter } from './metrics';
import { globalRateLimit } from './ratelimit.policy';
import { openApiSpec, DOCS_HTML } from './openapi';

export function createApp() {
  const app = express();
  app.disable('x-powered-by');
  // P4 OpenAPI registered FIRST (app-level) so no auth-enforcing router can shadow it.
  app.get('/api/openapi.json', (_req, res) => res.json(openApiSpec));
  app.get('/api/docs', (_req, res) => { res.setHeader('Content-Type', 'text/html; charset=utf-8'); res.send(DOCS_HTML); });
  app.use((req, res, next) => {
    const requestId = randomUUID();
    res.setHeader('X-Request-Id', requestId);
    (req as express.Request & { requestId?: string }).requestId = requestId;
    next();
  });
  app.use(helmet({ crossOriginResourcePolicy: { policy: 'cross-origin' } }));
  app.use(cors({ origin: config.corsOrigin.split(',').map((v) => v.trim()) }));
  // P7: metrics for every request + global rate limiting (public endpoints exempted inside the factory).
  app.use(metricsMiddleware);
  app.use(globalRateLimit());
  app.use(express.json({ limit: '1mb', verify: (req, _res, buffer) => {
    // body-parser types `req` as http.IncomingMessage, which has no originalUrl.
    const originalUrl = (req as express.Request).originalUrl ?? '';
    if (originalUrl.startsWith('/api/meta/webhook') || originalUrl.startsWith('/api/whatsapp/webhook') || originalUrl.startsWith('/api/instagram/webhook') || originalUrl.startsWith('/api/payments/webhook')) {
      (req as typeof req & { rawBody?: Buffer }).rawBody = Buffer.from(buffer);
    }
  } }));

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
  // Public infrastructure routers FIRST so no auth-enforcing router shadows them.
  app.use('/api', metricsRouter);
  // V0.94 feature routers — registered BEFORE routers that enforce auth at
  // router level (commerce/delivery/chat/marketing/crm/admin/backup) so their
  // public endpoints + own per-route auth aren't shadowed with 401/403.
  app.use('/api', paymentsRoutes);
  app.use('/api', notificationsRoutes);
  app.use('/api', analyticsRoutes);
  app.use('/api', searchRoutes);
  app.use('/api', otpRoutes);
  app.use('/api', commerceExtraRoutes);
  app.use('/api', deliveryExtraRoutes);
  app.use('/api', purchaseRoutes);
  app.use('/api', approvalsRoutes);
  app.use('/api', reportsRoutes);
  app.use('/api', landingRoutes);
  app.use('/api', invoiceRoutes);
  app.use('/api', whatsappOrderRoutes);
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
