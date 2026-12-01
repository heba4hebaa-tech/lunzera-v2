import { Router } from 'express';
import { z } from 'zod';
import rateLimit from 'express-rate-limit';
import { requireAuth, requireAdmin } from './auth';
import { generateAiReply, professionalFallback } from './ai-reply';
import { searchWeb, webSearchConfigured } from './web-search';

const router = Router();
const limiter = rateLimit({ windowMs: 60_000, limit: 12, standardHeaders: true, legacyHeaders: false,
  message: { success: false, message: 'تم تجاوز عدد طلبات المساعد مؤقتاً. حاول بعد دقيقة.' } });
const model = process.env.OPENAI_MODEL || 'gpt-6.2-astra';

// Professional AI-assisted reply for the Messenger/social inbox (draft only).
router.post('/admin/ai/reply-suggestion', requireAuth, requireAdmin, limiter, async (req, res) => {
  const b = z.object({ text: z.string().trim().min(2).max(3000) }).safeParse(req.body);
  if (!b.success) return res.status(400).json({ success: false, message: 'نص الرسالة غير صحيح.' });
  const draft = await generateAiReply(b.data.text);
  return res.json({ success: true, draft: draft || professionalFallback(), ai: Boolean(draft), requiresHumanApproval: true });
});

router.get('/admin/assistant/status', requireAuth, requireAdmin, (_req, res) => {
  res.json({ success: true, configured: Boolean(process.env.OPENAI_API_KEY), model: process.env.OPENAI_API_KEY ? model : null,
    mode: 'draft_only', autoSend: false, webSearch: webSearchConfigured() });
});

// Generates a draft only. It never sends messages to customers or social platforms.
// AI-generated product description (Arabic + English). Draft only; never persisted automatically.
router.post('/admin/ai/product-description', requireAuth, requireAdmin, limiter, async (req, res) => {
  const parsed = z.object({
    nameAr: z.string().trim().min(2).max(160),
    nameEn: z.string().trim().max(160).optional(),
    categoryAr: z.string().trim().max(120).optional(),
    notes: z.string().trim().max(1000).optional(),
    language: z.enum(['ar','en']).default('ar')
  }).safeParse(req.body);
  if (!parsed.success) return res.status(400).json({ success:false, message:'بيانات المنتج غير صحيحة.' });
  const apiKey = process.env.OPENAI_API_KEY;
  if (!apiKey) return res.status(503).json({ success:false, code:'AI_DISABLED', message:'المساعد غير مفعّل. أضف OPENAI_API_KEY إلى بيئة الخادم ثم أعد تشغيل API.' });
  const { nameAr, nameEn, categoryAr, notes, language } = parsed.data;
  const prompt = language === 'ar'
    ? `اكتب وصفاً تسويقياً موجزاً (3-5 جمل) بالعربية لمنتج متجر LUNZERA. لا تخترع سعراً أو مخزوناً أو سياسة شحن. المنتج: ${nameAr}${nameEn ? ' / '+nameEn : ''}${categoryAr ? '. الفئة: '+categoryAr : ''}${notes ? '. ملاحظات: '+notes : ''}`
    : `Write a concise (3-5 sentences) English marketing description for a LUNZERA product. Do not invent price, stock, or shipping policy. Product: ${nameEn || nameAr}${categoryAr ? '. Category: '+categoryAr : ''}${notes ? '. Notes: '+notes : ''}`;
  try {
    const response = await fetch('https://api.openai.com/v1/responses', {
      method:'POST', headers:{ 'Content-Type':'application/json', Authorization:`Bearer ${apiKey}` },
      body:JSON.stringify({ model, instructions:'أنت مساعد كتابة لمتجر أزياء LUNZERA. أخرج نصاً مقترحاً فقط.', input: prompt })
    });
    const data = await response.json() as { output_text?:string; error?:{message?:string} };
    if (!response.ok) return res.status(502).json({ success:false, message:data.error?.message || 'تعذر إنشاء الوصف من مزود الذكاء الاصطناعي.' });
    const description = (data.output_text || '').trim();
    if (!description) return res.status(502).json({ success:false, message:'لم يرجع المساعد نصاً قابلاً للاستخدام.' });
    return res.json({ success:true, description, language, requiresHumanApproval:true, autoSaved:false });
  } catch {
    return res.status(502).json({ success:false, message:'تعذر الاتصال بخدمة المساعد حالياً.' });
  }
});

router.post('/admin/assistant/draft', requireAuth, requireAdmin, limiter, async (req, res) => {
  const parsed = z.object({
    task: z.enum(['customer_reply','product_caption','campaign_ideas','rewrite']),
    text: z.string().trim().min(2).max(5000),
    context: z.string().trim().max(4000).optional(),
    tone: z.enum(['luxury','friendly','professional']).default('friendly'),
    language: z.enum(['ar','en']).default('ar')
  }).safeParse(req.body);
  if (!parsed.success) return res.status(400).json({ success:false, message:'بيانات الطلب غير صحيحة.' });
  const apiKey = process.env.OPENAI_API_KEY;
  if (!apiKey) return res.status(503).json({ success:false, message:'المساعد غير مفعّل. أضف OPENAI_API_KEY إلى بيئة الخادم ثم أعد تشغيل API.' });
  const taskLabels = { customer_reply:'اكتب مسودة رد لخدمة العملاء', product_caption:'اكتب وصفاً تسويقياً لمنتج', campaign_ideas:'اقترح أفكار حملة تسويقية', rewrite:'حسّن النص مع الحفاظ على معناه' };
  const toneLabels = { luxury:'فاخر وراقٍ', friendly:'ودود وواضح', professional:'احترافي ومباشر' };
  try {
    const response = await fetch('https://api.openai.com/v1/responses', {
      method:'POST', headers:{ 'Content-Type':'application/json', Authorization:`Bearer ${apiKey}` },
      body:JSON.stringify({ model, instructions:`أنت مساعد كتابة لمتجر أزياء اسمه LUNZERA. ${taskLabels[parsed.data.task]}. اكتب باللغة ${parsed.data.language === 'ar' ? 'العربية' : 'الإنجليزية'} وبأسلوب ${toneLabels[parsed.data.tone]}. لا تخترع أسعاراً أو مخزوناً أو سياسات شحن أو استرجاع. إذا كانت معلومة ناقصة فاذكر أنها تحتاج تأكيداً. أخرج نصاً مقترحاً فقط ولا تدّع إرسال أي رسالة.`, input:`النص أو الطلب:\n${parsed.data.text}\n\nسياق إضافي موثوق من الموظف:\n${parsed.data.context || 'لا يوجد'}` })
    });
    const data = await response.json() as { output_text?:string; error?:{message?:string} };
    if (!response.ok) return res.status(502).json({ success:false, message:data.error?.message || 'تعذر إنشاء المسودة من مزود الذكاء الاصطناعي.' });
    const draft = (data.output_text || '').trim();
    if (!draft) return res.status(502).json({ success:false, message:'لم يرجع المساعد نصاً قابلاً للاستخدام.' });
    return res.json({ success:true, draft, autoSent:false, requiresHumanApproval:true });
  } catch {
    return res.status(502).json({ success:false, message:'تعذر الاتصال بخدمة المساعد حالياً.' });
  }
});

// Exa web search: admin-only retrieval of relevant public pages (sources for drafts).
router.post('/admin/assistant/web-search', requireAuth, requireAdmin, limiter, async (req, res) => {
  const parsed = z.object({
    query: z.string().trim().min(2).max(400),
    numResults: z.number().int().min(1).max(10).default(5)
  }).safeParse(req.body);
  if (!parsed.success) return res.status(400).json({ success:false, message:'أدخل عبارة بحث صحيحة (حرفان على الأقل).' });
  if (!webSearchConfigured()) return res.status(503).json({ success:false, code:'EXA_DISABLED', message:'البحث في الويب غير مفعّل. أضف EXA_API_KEY إلى بيئة الخادم ثم أعد تشغيل API.' });
  try {
    const result = await searchWeb(parsed.data.query, parsed.data.numResults);
    return res.json({ success:true, provider:'exa', query: result?.query || parsed.data.query, results: result?.results || [] });
  } catch {
    return res.status(502).json({ success:false, message:'تعذر الاتصال بخدمة البحث في الويب حالياً.' });
  }
});
export default router;
