import { pool } from './db';
import { notifyUser } from './order-notifications';

/** Notifies customers whose target price has been reached (shared by the admin route and the worker). */
export async function runPriceAlertChecks(): Promise<{ sent: number }> {
  const r = await pool.query(
    `SELECT pa.id,pa.user_id,p.name_ar,p.price_lyd,pa.target_price_lyd
     FROM price_alerts pa JOIN products p ON p.id=pa.product_id
     WHERE p.is_active=TRUE AND p.price_lyd <= pa.target_price_lyd
       AND (pa.last_notified_at IS NULL OR pa.last_notified_at < NOW() - interval '24 hours')`,
  );
  let sent = 0;
  for (const row of r.rows) {
    void notifyUser(row.user_id, 'انخفض سعر منتج تتابعه 🔻', `أصبح سعر ${row.name_ar} ${Number(row.price_lyd).toFixed(3)} د.ل بدلاً من ${Number(row.target_price_lyd).toFixed(3)} د.ل.`, 'promotions');
    await pool.query('UPDATE price_alerts SET last_notified_at=NOW() WHERE id=$1', [row.id]);
    sent++;
  }
  return { sent };
}

/** Notifies watchers that a product is back in stock (watchlist = price alerts with notify_on_restock). */
export async function runRestockAlertChecks(): Promise<{ sent: number }> {
  const restock = await pool.query(
    `SELECT pa.id,pa.user_id,p.name_ar FROM price_alerts pa JOIN products p ON p.id=pa.product_id
     WHERE pa.notify_on_restock=TRUE AND p.is_active=TRUE
       AND EXISTS (SELECT 1 FROM product_variants v WHERE v.product_id=p.id AND v.is_active=TRUE AND v.stock_quantity>0)
       AND (pa.last_stock_notified_at IS NULL OR pa.last_stock_notified_at < NOW() - interval '7 days')`,
  );
  let sent = 0;
  for (const row of restock.rows) {
    void notifyUser(row.user_id, 'المنتج متوفر الآن ✅', `عاد ${row.name_ar} إلى المخزون. طلبه الآن من متجر LUNZERA.`, 'promotions');
    await pool.query('UPDATE price_alerts SET last_stock_notified_at=NOW() WHERE id=$1', [row.id]);
    sent++;
  }
  // V0.94 S4: standalone restock_alerts table (optional; older databases skip).
  try {
    const standalone = await pool.query(
      `SELECT ra.id,ra.user_id,p.name_ar FROM restock_alerts ra JOIN products p ON p.id=ra.product_id
       WHERE p.is_active=TRUE
         AND EXISTS (SELECT 1 FROM product_variants v WHERE v.product_id=p.id AND v.is_active=TRUE AND v.stock_quantity>0
                     AND (ra.variant_id IS NULL OR v.id=ra.variant_id))
         AND (ra.last_notified_at IS NULL OR ra.last_notified_at < NOW() - interval '7 days')`,
    );
    for (const row of standalone.rows) {
      void notifyUser(row.user_id, 'المنتج متوفر الآن ✅', `عاد ${row.name_ar} إلى المخزون. طلبه الآن من متجر LUNZERA.`, 'promotions');
      await pool.query('UPDATE restock_alerts SET last_notified_at=NOW() WHERE id=$1', [row.id]);
      sent++;
    }
  } catch { /* restock_alerts may not exist on older databases; ignore */ }
  return { sent };
}
