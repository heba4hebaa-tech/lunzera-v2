import { Router } from 'express';
import { randomUUID } from 'node:crypto';
import { z } from 'zod';
import { pool } from './db';
import { requireAuth } from './auth';
import { canTransitionPaymentIntent, verifyPaymentWebhookSignature } from './payments.policy';
import { notifyUser } from './order-notifications';

const router = Router();
const uuid = z.string().uuid();

function customerOnly(req: any, res: any): boolean {
  if (!req.authUser || req.authUser.userType !== 'customer') {
    res.status(403).json({ success: false, message: 'هذه الخدمة متاحة لحسابات العملاء فقط.' });
    return false;
  }
  return true;
}

const providerName = (): string => (process.env.PAYMENT_PROVIDER || 'manual_gateway').trim() || 'manual_gateway';

// S1: create a payment intent for an unpaid order owned by the caller.
router.post('/payments/intent', requireAuth, async (req, res, next) => {
  if (!customerOnly(req, res)) return;
  const body = uuid.safeParse(req.body?.orderId);
  if (!body.success) return res.status(400).json({ success: false, message: 'معرف الطلب غير صحيح.' });
  try {
    const order = await pool.query(
      `SELECT id,total_lyd,payment_status FROM orders WHERE id=$1 AND customer_id=$2`,
      [body.data, req.authUser!.id],
    );
    if (!order.rowCount) return res.status(404).json({ success: false, message: 'الطلب غير موجود.' });
    if (order.rows[0].payment_status === 'paid') return res.status(409).json({ success: false, message: 'الطلب مدفوع بالفعل.' });
    const provider = providerName();
    const id = randomUUID();
    const providerRef = `${provider}:${id}`;
    const r = await pool.query(
      `INSERT INTO payment_intents(id,order_id,customer_id,amount_lyd,provider,status,provider_ref)
       VALUES($1,$2,$3,$4,$5,'pending',$6) RETURNING id,provider,amount_lyd,status`,
      [id, body.data, req.authUser!.id, order.rows[0].total_lyd, provider, providerRef],
    );
    return res.status(201).json({
      success: true,
      paymentIntentId: r.rows[0].id,
      provider: r.rows[0].provider,
      amountLyd: Number(r.rows[0].amount_lyd),
      status: r.rows[0].status,
    });
  } catch (error) { return next(error); }
});

// S1: read the intent state (polling screen).
router.get('/payments/:id', requireAuth, async (req, res, next) => {
  if (!customerOnly(req, res)) return;
  const id = uuid.safeParse(req.params.id);
  if (!id.success) return res.status(400).json({ success: false, message: 'معرّف الدفع غير صحيح.' });
  try {
    const r = await pool.query(
      `SELECT id,order_id,provider,status,amount_lyd,created_at,updated_at
       FROM payment_intents WHERE id=$1 AND customer_id=$2`,
      [id.data, req.authUser!.id],
    );
    if (!r.rowCount) return res.status(404).json({ success: false, message: 'نيّة الدفع غير موجودة.' });
    const row = r.rows[0];
    return res.json({
      success: true,
      paymentIntent: {
        id: row.id, orderId: row.order_id, provider: row.provider, status: row.status,
        amountLyd: Number(row.amount_lyd), createdAt: row.created_at, updatedAt: row.updated_at,
      },
    });
  } catch (error) { return next(error); }
});

// S1: provider webhook — HMAC-SHA256 on x-signature when PAYMENTS_WEBHOOK_SECRET is set.
router.post('/payments/webhook', async (req, res, next) => {
  try {
    const raw = (req as any).rawBody as Buffer | undefined;
    const secret = process.env.PAYMENTS_WEBHOOK_SECRET?.trim() || undefined;
    const nodeEnv = process.env.NODE_ENV || 'development';
    const check = verifyPaymentWebhookSignature(raw ?? JSON.stringify(req.body ?? {}), req.header('x-signature'), secret, nodeEnv);
    if (!check.ok) return res.status(401).json({ success: false, message: 'توقيع الويب هوك غير مقبول.' });
    const body = z.object({
      providerRef: z.string().trim().min(3).max(160).optional(),
      paymentIntentId: uuid.optional(),
      status: z.enum(['paid', 'failed']),
    }).refine((v) => Boolean(v.providerRef || v.paymentIntentId), { message: 'providerRef أو paymentIntentId مطلوب.' }).safeParse(req.body);
    if (!body.success) return res.status(400).json({ success: false, message: 'بيانات الدفع غير صحيحة.' });

    const found = await pool.query(
      `SELECT * FROM payment_intents
       WHERE ($1::uuid IS NOT NULL AND id=$1) OR provider_ref=$2
       ORDER BY created_at DESC LIMIT 1`,
      [body.data.paymentIntentId || null, body.data.providerRef || null],
    );
    if (!found.rowCount) return res.status(404).json({ success: false, message: 'نيّة الدفع غير موجودة.' });
    const intent = found.rows[0];
    if (!canTransitionPaymentIntent(intent.status, body.data.status)) {
      if (intent.status === body.data.status) return res.json({ success: true, duplicate: true, status: intent.status });
      return res.status(409).json({ success: false, message: `لا يمكن نقل نيّة الدفع من ${intent.status} إلى ${body.data.status}.` });
    }

    const client = await pool.connect();
    try {
      await client.query('BEGIN');
      await client.query(
        `UPDATE payment_intents SET status=$2,raw=$3,updated_at=NOW() WHERE id=$1`,
        [intent.id, body.data.status, JSON.stringify({ providerRef: body.data.providerRef || null, at: new Date().toISOString() })],
      );
      const order = await client.query('SELECT id,status,payment_status,customer_id FROM orders WHERE id=$1 FOR UPDATE', [intent.order_id]);
      if (order.rowCount) {
        const target = body.data.status === 'paid' ? 'paid' : (order.rows[0].payment_status === 'paid' ? 'paid' : 'failed');
        await client.query('UPDATE orders SET payment_status=$2,updated_at=NOW() WHERE id=$1', [intent.order_id, target]);
        await client.query(
          `INSERT INTO audit_logs(actor_user_id,action,entity_type,entity_id,details) VALUES(NULL,'payment.webhook','payment_intent',$1,$2)`,
          [intent.id, JSON.stringify({ orderId: intent.order_id, status: body.data.status, providerRef: body.data.providerRef || null, provider: intent.provider })],
        );
      }
      await client.query('COMMIT');
    } catch (error) {
      await client.query('ROLLBACK');
      throw error;
    } finally { client.release(); }

    if (body.data.status === 'paid') {
      void notifyUser(String(intent.customer_id), 'تم تأكيد الدفع ✅', `تم استلام الدفعة لطلبك بمبلغ ${Number(intent.amount_lyd).toFixed(3)} د.ل.`, 'payment');
    }
    return res.json({ success: true, status: body.data.status });
  } catch (error) { return next(error); }
});

export default router;
