import { pool } from './db';
import { resolveAutoReply } from './routes.features';

type Provider = 'messenger' | 'whatsapp' | 'instagram';
type Args = { conversationId: string; participantId: string; pageId: string };

const GRAPH = 'https://graph.facebook.com/v21.0';

export async function maybeAutoReply(provider: Provider, args: Args): Promise<void> {
  try {
    const last = await pool.query(
      `SELECT message_text FROM social_messages WHERE conversation_id=$1 AND direction='inbound' ORDER BY created_at DESC LIMIT 1`,
      [args.conversationId],
    );
    const incoming = String(last.rows[0]?.message_text || '');
    const text = await resolveAutoReply(incoming);
    if (!text) return;

    const settingsResult = await pool.query("SELECT value FROM app_settings WHERE key='social'");
    const settings = (settingsResult.rows[0]?.value || {}) as Record<string, string>;

    let url = '';
    let body: Record<string, unknown> = {};

    if (provider === 'whatsapp') {
      const phoneId = settings.whatsappPhoneNumberId;
      const token = settings.whatsappAccessToken;
      if (!phoneId || !token || !args.participantId) return;
      const last = await pool.query(
        `SELECT COALESCE(provider_timestamp,created_at) AS at FROM social_messages
         WHERE conversation_id=$1 AND direction='inbound' ORDER BY at DESC LIMIT 1`,
        [args.conversationId],
      );
      const at = last.rows[0]?.at ? new Date(last.rows[0].at).getTime() : 0;
      if (!at || Date.now() - at > 24 * 60 * 60 * 1000) return;
      url = `${GRAPH}/${phoneId}/messages`;
      body = { messaging_product: 'whatsapp', recipient_type: 'individual', to: args.participantId, type: 'text', text: { preview_url: false, body: text } };
      await send(provider, args, token, url, body, text);
      return;
    }

    if (provider === 'messenger') {
      const token = settings.metaAccessToken;
      if (!token || !args.pageId || !args.participantId) return;
      url = `${GRAPH}/${args.pageId}/messages`;
      body = { recipient: { id: args.participantId }, message: { text } };
      await send(provider, args, token, url, body, text);
      return;
    }

    const token = settings.instagramAccessToken;
    if (!token || !args.pageId || !args.participantId) return;
    url = `${GRAPH}/${args.pageId}/messages`;
    body = { recipient: { id: args.participantId }, message: { text } };
    await send(provider, args, token, url, body, text);
  } catch (error) { console.error('Auto reply failed:', error); }
}

async function send(provider: Provider, args: Args, token: string, url: string, body: Record<string, unknown>, text: string) {
  const response = await fetch(url, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}` },
    body: JSON.stringify(body),
  });
  const data = await response.json() as { messages?: Array<{ id?: string }>; message_id?: string; error?: { message?: string } };
  if (!response.ok) { console.error('Auto reply provider error:', provider, data.error?.message || response.status); return; }
  const messageId = data.messages?.[0]?.id || data.message_id || null;
  await pool.query(
    `INSERT INTO social_messages(conversation_id,provider_message_id,direction,message_text,delivery_status,provider_timestamp)
     VALUES($1,$2,'outbound',$3,'sent',NOW())`,
    [args.conversationId, `${provider}:${messageId || Date.now()}`, text],
  );
  await pool.query('UPDATE social_conversations SET last_message_text=$2,last_message_at=NOW(),updated_at=NOW() WHERE id=$1', [args.conversationId, text]);
}
