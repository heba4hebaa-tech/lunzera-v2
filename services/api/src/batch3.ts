import { randomBytes } from 'node:crypto';
import { pool } from './db';
import { sendPushToRoles } from './push';

export type LoyaltySettings = {
  enabled: boolean;
  pointsPer100Lyd: number;
  redeemPoints: number;
  redeemValueLyd: number;
  lowStockThreshold: number;
};

export const defaultLoyalty: LoyaltySettings = {
  enabled: true, pointsPer100Lyd: 1, redeemPoints: 100, redeemValueLyd: 10, lowStockThreshold: 5,
};

export async function getLoyaltySettings(): Promise<LoyaltySettings> {
  try {
    const r = await pool.query("SELECT value FROM app_settings WHERE key='loyalty'");
    if (!r.rowCount) return { ...defaultLoyalty };
    const v = r.rows[0].value || {};
    return {
      enabled: v.enabled !== false,
      pointsPer100Lyd: Number(v.pointsPer100Lyd ?? defaultLoyalty.pointsPer100Lyd),
      redeemPoints: Number(v.redeemPoints ?? defaultLoyalty.redeemPoints),
      redeemValueLyd: Number(v.redeemValueLyd ?? defaultLoyalty.redeemValueLyd),
      lowStockThreshold: Number(v.lowStockThreshold ?? defaultLoyalty.lowStockThreshold),
    };
  } catch {
    return { ...defaultLoyalty };
  }
}

/** Award loyalty points for a delivered order exactly once. */
export async function awardLoyaltyForOrder(orderId: string): Promise<{ points: number } | null> {
  const settings = await getLoyaltySettings();
  if (!settings.enabled) return null;
  const key = `order_delivered:${orderId}`;
  try {
    const order = await pool.query(
      `SELECT customer_id,total_lyd FROM orders WHERE id=$1 AND status='delivered' AND customer_id IS NOT NULL`,
      [orderId],
    );
    if (!order.rowCount) return null;
    const points = Math.floor((Number(order.rows[0].total_lyd) / 100) * settings.pointsPer100Lyd);
    if (points <= 0) return null;
    const client = await pool.connect();
    try {
      await client.query('BEGIN');
      const dupe = await client.query(
        'SELECT 1 FROM customer_loyalty_transactions WHERE customer_id=$1 AND idempotency_key=$2',
        [order.rows[0].customer_id, key],
      );
      if (dupe.rowCount) { await client.query('ROLLBACK'); return null; }
      await client.query(
        `INSERT INTO customer_loyalty_accounts(customer_id,balance_points) VALUES($1,0) ON CONFLICT(customer_id) DO NOTHING`,
        [order.rows[0].customer_id],
      );
      const acc = await client.query(
        'SELECT balance_points FROM customer_loyalty_accounts WHERE customer_id=$1 FOR UPDATE',
        [order.rows[0].customer_id],
      );
      const after = Number(acc.rows[0].balance_points) + points;
      await client.query('UPDATE customer_loyalty_accounts SET balance_points=$2,updated_at=NOW() WHERE customer_id=$1',
        [order.rows[0].customer_id, after]);
      await client.query(
        `INSERT INTO customer_loyalty_transactions(customer_id,actor_user_id,points,reason,balance_after,idempotency_key)
         VALUES($1,NULL,$2,$3,$4,$5)`,
        [order.rows[0].customer_id, points, 'نقاط طلب مكتمل', after, key],
      );
      // Referral reward: the inviter earns points once, on the invited customer's first delivered order.
      try {
        const ref = await client.query('SELECT referrer_id FROM referrals WHERE referred_id=$1', [order.rows[0].customer_id]);
        if (ref.rowCount) {
          const refKey = 'referral_order_delivered:' + orderId;
          const dupeRef = await client.query(
            'SELECT 1 FROM customer_loyalty_transactions WHERE customer_id=$1 AND idempotency_key=$2',
            [ref.rows[0].referrer_id, refKey],
          );
          if (!dupeRef.rowCount) {
            await client.query(
              'INSERT INTO customer_loyalty_accounts(customer_id,balance_points) VALUES($1,0) ON CONFLICT(customer_id) DO NOTHING',
              [ref.rows[0].referrer_id],
            );
            const refAcc = await client.query(
              'SELECT balance_points FROM customer_loyalty_accounts WHERE customer_id=$1 FOR UPDATE',
              [ref.rows[0].referrer_id],
            );
            const refAfter = Number(refAcc.rows[0].balance_points) + 20;
            await client.query(
              'UPDATE customer_loyalty_accounts SET balance_points=$2,updated_at=NOW() WHERE customer_id=$1',
              [ref.rows[0].referrer_id, refAfter],
            );
            await client.query(
              `INSERT INTO customer_loyalty_transactions(customer_id,actor_user_id,points,reason,balance_after,idempotency_key)
               VALUES($1,NULL,$2,$3,$4,$5)`,
              [ref.rows[0].referrer_id, 20, 'نقاط إحالة عميل جديد', refAfter, refKey],
            );
          }
        }
      } catch (refError) { console.error('referral award skipped:', refError); }
      await client.query('COMMIT');
      return { points };
    } catch (e) {
      await client.query('ROLLBACK');
      throw e;
    } finally {
      client.release();
    }
  } catch (error) {
    console.error('loyalty award failed:', error);
    return null;
  }
}

/** Find variants at or below the configured threshold, notify admins, return them. */
export async function scanLowStock(): Promise<{ threshold: number; items: Array<Record<string, unknown>>; push: unknown }> {
  const settings = await getLoyaltySettings();
  const threshold = settings.lowStockThreshold;
  const r = await pool.query(
    `SELECT pv.id AS variant_id,pv.sku,pv.stock_quantity,pv.color_name,pv.size_name,p.id AS product_id,p.name_ar
       FROM product_variants pv JOIN products p ON p.id=pv.product_id
      WHERE pv.is_active=TRUE AND pv.stock_quantity <= $1
      ORDER BY pv.stock_quantity ASC LIMIT 50`,
    [threshold],
  );
  const items = r.rows.map((x) => ({
    variantId: x.variant_id, productId: x.product_id, productName: x.name_ar, sku: x.sku,
    color: x.color_name, size: x.size_name, stock: Number(x.stock_quantity),
  }));
  let push: unknown = { sent: 0 };
  if (items.length) {
    const top = items.slice(0, 3).map((i) => `${i.productName} (${i.stock})`).join('، ');
    await pool.query(
      `INSERT INTO app_notifications(title_ar,body_ar,target_role,created_by) VALUES($1,$2,'admin',NULL)`,
      ['تنبيه مخزون منخفض', `${items.length} صنف وصل الحد الأدنى: ${top}`],
    );
    push = await sendPushToRoles(['admin', 'manager'], 'تنبيه مخزون منخفض', `${items.length} صنف وصل الحد الأدنى للمخزون.`);
  }
  return { threshold, items, push };
}

/** Remember when each social webhook last delivered a payload (health monitor). */
export async function recordWebhookHit(channel: string) {
  try {
    const key = 'webhook_health';
    const r = await pool.query('SELECT value FROM app_settings WHERE key=$1', [key]);
    const current = (r.rows[0]?.value || {}) as Record<string, { last?: string; hits?: number }>;
    const prev = current[channel] || { hits: 0 };
    current[channel] = { last: new Date().toISOString(), hits: Number(prev.hits || 0) + 1 };
    await pool.query(
      `INSERT INTO app_settings(key,value,updated_by) VALUES($1,$2,NULL)
       ON CONFLICT(key) DO UPDATE SET value=EXCLUDED.value,updated_at=NOW()`,
      [key, current],
    );
  } catch (error) {
    console.error('webhook health record failed:', error);
  }
}

/** Turn loyalty points into a single-use coupon the customer can apply at checkout. */
export async function redeemLoyaltyPoints(customerId: string): Promise<{ code: string; valueLyd: number; points: number }> {
  const settings = await getLoyaltySettings();
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    const acc = await client.query('SELECT balance_points FROM customer_loyalty_accounts WHERE customer_id=$1 FOR UPDATE', [customerId]);
    if (!acc.rowCount || Number(acc.rows[0].balance_points) < settings.redeemPoints) {
      throw new Error('INSUFFICIENT_POINTS');
    }
    const after = Number(acc.rows[0].balance_points) - settings.redeemPoints;
    await client.query('UPDATE customer_loyalty_accounts SET balance_points=$2,updated_at=NOW() WHERE customer_id=$1', [customerId, after]);
    const key = `redeem:${Date.now()}:${randomBytes(4).toString('hex')}`;
    await client.query(
      `INSERT INTO customer_loyalty_transactions(customer_id,actor_user_id,points,reason,balance_after,idempotency_key)
       VALUES($1,NULL,$2,$3,$4,$5)`,
      [customerId, -settings.redeemPoints, 'استبدال نقاط بقسيمة', after, key],
    );
    const code = `LYD${randomBytes(4).toString('hex').toUpperCase().slice(0, 8)}`;
    await client.query(
      `INSERT INTO coupons(code,description,discount_type,discount_value,per_user_limit,created_by)
       VALUES($1,$2,'fixed',$3,1,$4)`,
      [code, 'قسيمة من نقاط الولاء', settings.redeemValueLyd, customerId],
    );
    await client.query('COMMIT');
    return { code, valueLyd: settings.redeemValueLyd, points: settings.redeemPoints };
  } catch (e) {
    await client.query('ROLLBACK');
    throw e;
  } finally {
    client.release();
  }
}
