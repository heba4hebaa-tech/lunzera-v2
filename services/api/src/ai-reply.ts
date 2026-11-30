const FALLBACK = 'أهلاً بك في LUNZERA 🌿 يسعدنا تواصلك معنا. فريق خدمة العملاء سيراجع رسالتك ويعود إليك في أقرب وقت. إن كان لديك رقم طلب، أرسله لنا لتسريع الخدمة. شكراً لثقتك بنا.';

export async function generateAiReply(message: string): Promise<string | null> {
  const key = process.env.OPENAI_API_KEY;
  if (!key || !message?.trim()) return null;
  try {
    const res = await fetch('https://api.openai.com/v1/responses', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${key}` },
      body: JSON.stringify({
        model: process.env.OPENAI_MODEL || 'gpt-6.2-astra',
        instructions: 'أنت مساعد خدمة عملاء محترف لمتجر LUNZERA للأزياء في ليبيا. ارد بالعربية الفصحى البسيطة والودية. كن موجزاً (جملتان إلى أربع). لا تخترع أسعاراً أو مخزوناً أو تواريخ تسليم أو سياسات غير معروفة. لا تعد بإرسال شيء تلقائياً. إن احتجت رقم الطلب اطلبه بلطف.',
        input: `رسالة العميل: ${message.slice(0, 3000)}`,
      }),
    });
    const data = await res.json() as { output_text?: string };
    const text = (data.output_text || '').trim();
    return res.ok && text ? text : null;
  } catch { return null; }
}

export function professionalFallback(): string { return FALLBACK; }
