import { Router } from 'express';

/** P4: hand-built OpenAPI 3.1 spec for the ~30 most important endpoints + a no-CDN docs page. */

const bearer = { type: 'http', scheme: 'bearer', bearerFormat: 'JWT' } as const;
const json = { 'application/json': { schema: { type: 'object' } } } as const;

function op(summary: string, auth = false, tags: string[] = []) {
  return {
    summary,
    tags,
    ...(auth ? { security: [{ bearerAuth: [] }] } : {}),
    responses: { '200': { description: 'OK', content: json } },
  };
}

export const openApiSpec = {
  openapi: '3.1.0',
  info: { title: 'LUNZERA API', version: '0.94.0', description: 'منصة التجارة وإدارة التوصيل — API' },
  servers: [{ url: '/api' }],
  components: { securitySchemes: { bearerAuth: bearer } },
  paths: {
    '/auth/login': { post: op('تسجيل الدخول', false, ['auth']) },
    '/auth/register': { post: op('إنشاء حساب', false, ['auth']) },
    '/auth/me': { get: op('الملف الشخصي', true, ['auth']) },
    '/auth/otp/request': { post: op('طلب رمز OTP', false, ['auth']) },
    '/auth/otp/verify': { post: op('التحقق من OTP', false, ['auth']) },
    '/products': { get: op('قائمة المنتجات', false, ['catalog']) },
    '/products/{id}': { get: op('تفاصيل المنتج', false, ['catalog']) },
    '/products/{id}/available-variants': { get: op('المتغيرات المتاحة', false, ['catalog']) },
    '/products/{id}/reviews': { get: op('تقييمات المنتج', false, ['reviews']), post: op('إضافة تقييم', true, ['reviews']) },
    '/search/suggest': { get: op('اقتراحات البحث', false, ['search']) },
    '/cart': { get: op('السلة', true, ['cart']) },
    '/cart/items': { post: op('إضافة للسلة', true, ['cart']) },
    '/cart/applicable-coupons': { get: op('كوبونات قابلة للتطبيق', true, ['cart']) },
    '/orders/checkout': { post: op('إتمام الطلب', true, ['orders']) },
    '/orders/my': { get: op('طلباتي', true, ['orders']) },
    '/orders/{id}/tracking': { get: op('تتبع الطلب', true, ['orders']) },
    '/orders/{id}/invoice': { get: op('فاتورة الطلب', true, ['orders']) },
    '/payments/intent': { post: op('بدء دفع', true, ['payments']) },
    '/payments/webhook': { post: op('webhook دفع', false, ['payments']) },
    '/notifications/prefs': { get: op('تفضيلات الإشعارات', true, ['notifications']), put: op('تحديث التفضيلات', true, ['notifications']) },
    '/notifications': { get: op('الإشعارات', true, ['notifications']) },
    '/loyalty/me': { get: op('النقاط', true, ['loyalty']) },
    '/admin/dashboard': { get: op('لوحة التحكم', true, ['admin']) },
    '/admin/analytics/overview': { get: op('تحليلات', true, ['admin']) },
    '/admin/orders': { get: op('الطلبات (إدارة)', true, ['admin']) },
    '/admin/orders/bulk-status': { post: op('تحديث جماعي', true, ['admin']) },
    '/admin/products': { post: op('إضافة منتج', true, ['admin']) },
    '/admin/purchase-orders': { get: op('أوامر الشراء', true, ['admin']), post: op('أمر شراء جديد', true, ['admin']) },
    '/admin/approvals': { get: op('الموافقات', true, ['admin']), post: op('طلب موافقة', true, ['admin']) },
    '/admin/delivery/calendar': { get: op('تقويم التوصيل', true, ['admin']) },
  },
} as const;

export const DOCS_HTML = `<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8"><title>LUNZERA API</title>
<style>body{font-family:sans-serif;margin:24px;background:#111;color:#eee}pre{background:#1c1c22;padding:16px;border-radius:8px;overflow:auto}</style></head>
<body><h1>LUNZERA API — OpenAPI</h1><p>المواصفة متاحة في <a href="/api/openapi.json">/api/openapi.json</a></p>
<pre id="s"></pre><script>fetch('/api/openapi.json').then(r=>r.json()).then(j=>{document.getElementById('s').textContent=JSON.stringify(j,null,2)})</script>
</body></html>`;

export const openapiRouter = Router()
  .get('/openapi.json', (_req, res) => res.json(openApiSpec))
  .get('/docs', (_req, res) => { res.setHeader('Content-Type', 'text/html; charset=utf-8'); res.send(DOCS_HTML); });
