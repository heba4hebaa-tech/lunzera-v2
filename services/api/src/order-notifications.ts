import { pool } from './db';
import { sendPushToUser, sendPushToRoles } from './push';

/** In-app + push notification targeted to one user. */
export async function notifyUser(userId: string, title: string, body: string): Promise<void> {
  try {
    const u = await pool.query('SELECT user_type FROM users WHERE id=$1 LIMIT 1', [userId]);
    if (!u.rowCount) return;
    await pool.query(
      `INSERT INTO app_notifications(title_ar,body_ar,target_role,user_id,created_by) VALUES($1,$2,$3,$4,$5)`,
      [title, body, u.rows[0].user_type, userId, userId],
    );
    await sendPushToUser(userId, title, body);
  } catch (error) {
    console.error('notifyUser failed', error instanceof Error ? error.message : error);
  }
}

/** In-app + push notification targeted to roles (admin/staff/courier/customer). */
export async function notifyRoles(roles: string[], title: string, body: string, actorId?: string | null): Promise<void> {
  try {
    await pool.query(
      `INSERT INTO app_notifications(title_ar,body_ar,target_role,created_by) VALUES($1,$2,$3,$4)`,
      [title, body, roles.includes('all') ? 'all' : roles[0] || 'all', actorId || null],
    );
    await sendPushToRoles(roles, title, body);
  } catch (error) {
    console.error('notifyRoles failed', error instanceof Error ? error.message : error);
  }
}

/** Notify the customer who owns an order and the management at once. */
export async function notifyCustomerAndAdmin(orderId: string, title: string, body: string, actorId?: string | null): Promise<void> {
  try {
    const r = await pool.query('SELECT customer_id FROM orders WHERE id=$1 LIMIT 1', [orderId]);
    if (r.rowCount && r.rows[0].customer_id) await notifyUser(r.rows[0].customer_id, title, body);
  } catch { /* ignore */ }
  await notifyRoles(['admin', 'staff'], title, body, actorId);
}
