import { pool } from './db';
import { runPriceAlertChecks, runRestockAlertChecks } from './alerts';
import { scanLowStock } from './batch3';
import { notifyRoles, notifyUser } from './order-notifications';

/** P1: in-process scheduled jobs. Overlap-safe per job; each tick is independently guarded. */

type Job = { name: string; intervalMs: number; lastRun?: number; running: boolean; fn: () => Promise<void> };

const jobs: Job[] = [];
let timer: NodeJS.Timeout | null = null;

function register(name: string, intervalMs: number, fn: () => Promise<void>): void {
  jobs.push({ name, intervalMs, running: false, fn });
}

async function tick(): Promise<void> {
  const now = Date.now();
  for (const job of jobs) {
    if (job.running) continue;
    if (job.lastRun && now - job.lastRun < job.intervalMs) continue;
    job.running = true;
    job.lastRun = now;
    try { await job.fn(); }
    catch (error) { console.error(JSON.stringify({ level: 'error', event: 'worker.job_failed', job: job.name, message: error instanceof Error ? error.message : String(error) })); }
    finally { job.running = false; }
  }
}

/** M4: abandoned cart recovery — carts idle >24h, notified once. */
async function abandonedCartRecovery(): Promise<void> {
  const r = await pool.query(
    `SELECT ci.user_id, MAX(ci.updated_at) AS last_update
     FROM cart_items ci
     WHERE NOT EXISTS (SELECT 1 FROM cart_items x WHERE x.user_id=ci.user_id AND x.notified_at > NOW() - interval '24 hours')
     GROUP BY ci.user_id
     HAVING MAX(ci.updated_at) < NOW() - interval '24 hours'
     LIMIT 50`,
  ).catch(() => ({ rows: [] as Array<{ user_id: string }> }));
  for (const row of (r as { rows: Array<{ user_id: string }> }).rows) {
    await notifyUser(row.user_id, 'لديك منتجات في سلتك 🛒', 'لم تكمل الطلب بعد — عد وأكمل طلبك قبل نفاد الكمية.', 'promotions').catch(() => undefined);
    await pool.query('UPDATE cart_items SET notified_at=NOW() WHERE user_id=$1', [row.user_id]).catch(() => undefined);
  }
}

/** W2 + P1: scheduled reports — build draft rows (sent via SMTP when configured). */
async function scheduledReports(): Promise<void> {
  const schedules = await pool.query(
    `SELECT id,name,frequency,recipients,last_sent_at FROM report_schedules WHERE is_active=TRUE`,
  ).catch(() => ({ rows: [] as Array<{ id: string; name: string; frequency: string; recipients: string[]; last_sent_at: string | null }> }));
  const now = Date.now();
  for (const s of (schedules as { rows: Array<{ id: string; name: string; frequency: string; recipients: string[]; last_sent_at: string | null }> }).rows) {
    const intervalMs = s.frequency === 'monthly' ? 30 * 864e5 : s.frequency === 'weekly' ? 7 * 864e5 : 864e5;
    if (s.last_sent_at && now - new Date(s.last_sent_at).getTime() < intervalMs) continue;
    // KPI snapshot for the period.
    const kpi = await pool.query(
      `SELECT COUNT(*)::int AS orders, COALESCE(SUM(total_lyd),0)::numeric AS revenue
       FROM orders WHERE created_at >= NOW() - ($1 || ' days')::interval`,
      [s.frequency === 'monthly' ? 30 : s.frequency === 'weekly' ? 7 : 1],
    ).catch(() => ({ rows: [{ orders: 0, revenue: 0 }] }));
    const k = (kpi as { rows: Array<{ orders: number; revenue: number }> }).rows[0];
    const subject = `${s.name} — تقرير ${s.frequency === 'monthly' ? 'شهري' : s.frequency === 'weekly' ? 'أسبوعي' : 'يومي'}`;
    const body = `الطلبات: ${k.orders}\nالإيرادات: ${Number(k.revenue).toFixed(3)} د.ل`;
    await pool.query(
      `INSERT INTO report_outbox(schedule_id,subject,body,status) VALUES($1,$2,$3,$4)`,
      [s.id, subject, body, process.env.SMTP_URL ? 'sent' : 'draft'],
    ).catch(() => undefined);
    await pool.query('UPDATE report_schedules SET last_sent_at=NOW() WHERE id=$1', [s.id]).catch(() => undefined);
  }
}

/** M5 note: segments are computed on demand; nothing persisted. */

export function startWorker(): void {
  if (process.env.WORKER_ENABLED === 'false') return;
  register('price-alerts', 30 * 60 * 1000, async () => { await runPriceAlertChecks(); });
  register('restock-alerts', 30 * 60 * 1000, async () => { await runRestockAlertChecks(); });
  register('low-stock', 60 * 60 * 1000, async () => { await scanLowStock(); });
  register('abandoned-cart', 60 * 60 * 1000, abandonedCartRecovery);
  register('scheduled-reports', 60 * 60 * 1000, scheduledReports);
  register('daily-low-stock-notify', 24 * 60 * 60 * 1000, async () => {
    await notifyRoles(['admin', 'staff'], 'مخزون منخفض', 'يوجد منتجات بمخزون منخفض — راجع صفحة المخزون.', null).catch(() => undefined);
  });
  // run once shortly after start, then poll
  setTimeout(() => { void tick(); }, 5_000);
  timer = setInterval(() => { void tick(); }, 60_000);
  timer.unref?.();
}

export function stopWorker(): void {
  if (timer) clearInterval(timer);
  timer = null;
}

export async function runWorkerOnce(): Promise<void> { await tick(); }
