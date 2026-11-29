import { cert, getApp, getApps, initializeApp } from 'firebase-admin/app';
import { getMessaging } from 'firebase-admin/messaging';
import { pool } from './db';

function adminApp() {
  const raw = process.env.FIREBASE_SERVICE_ACCOUNT_JSON;
  if (!raw) return null;
  if (!getApps().length) {
    const serviceAccount = JSON.parse(raw);
    initializeApp({ credential: cert(serviceAccount) });
  }
  return getApp();
}

export function pushConfigured(): boolean {
  return Boolean(process.env.FIREBASE_SERVICE_ACCOUNT_JSON);
}

export async function sendPushToRoles(roles: string[], title: string, body: string, imageUrl?: string | null) {
  if (!pushConfigured()) return { sent: 0, failed: 0, configured: false };
  const wantAll = roles.includes('all');
  const rolesToUse = wantAll ? [] : roles;
  const result = await pool.query(
    `SELECT DISTINCT t.token FROM app_push_tokens t
     JOIN users u ON u.id = t.user_id
     WHERE u.is_active = TRUE AND ($1::boolean OR u.user_type = ANY($2::text[]))`,
    [wantAll, rolesToUse],
  );
  const tokens: string[] = result.rows.map((r) => r.token);
  if (!tokens.length) return { sent: 0, failed: 0, configured: true };
  try {
    const response = await getMessaging(adminApp()!).sendEachForMulticast({
      tokens,
      notification: { title, body, ...(imageUrl ? { imageUrl } : {}) },
      data: { kind: 'lunzera_notification', clickAction: 'FLUTTER_NOTIFICATION_CLICK' },
    });
    return { sent: response.successCount, failed: response.failureCount, configured: true };
  } catch (error) {
    console.error('FCM send failed:', error);
    return { sent: 0, failed: tokens.length, configured: true };
  }
}
