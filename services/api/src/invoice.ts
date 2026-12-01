/** Self-contained printable Arabic invoice (RTL) shared by the customer and admin invoice routes. */

export type InvoiceItem = { productName: string; quantity: number; unitPriceLyd: number; lineTotalLyd: number };
export type InvoiceTimelineEntry = { status: string; createdAt: string | Date };
export type InvoiceData = {
  orderNumber: string | number;
  createdAt: string | Date;
  status: string;
  paymentMethod: string | null;
  paymentStatus: string | null;
  customerName: string | null;
  customerPhone?: string | null;
  address?: Record<string, unknown> | null;
  couponCode?: string | null;
  giftMessage?: string | null;
  giftWrap?: boolean;
  subtotalLyd: number;
  deliveryFeeLyd: number;
  discountLyd: number;
  giftWrapFeeLyd?: number;
  totalLyd: number;
  items: InvoiceItem[];
  timeline?: InvoiceTimelineEntry[];
};

const AMP = '&' + 'amp;';
const esc = (value: unknown): string => String(value ?? '')
  .replace(/&/g, AMP)
  .replace(/</g, '<' + 'lt;')
  .replace(/>/g, '>' + 'gt;')
  .replace(/"/g, '&' + 'quot;');

const money = (value: number): string => Number(value || 0).toFixed(3);

const STATUS_LABELS: Record<string, string> = {
  pending: 'قيد الانتظار', confirmed: 'مؤكد', preparing: 'قيد التجهيز',
  ready_for_delivery: 'جاهز للتوصيل', out_for_delivery: 'في الطريق', delivered: 'تم التسليم',
  cancelled: 'ملغي', failed_delivery: 'فشل التوصيل',
};

export function renderInvoiceHtml(data: InvoiceData): string {
  const rows = data.items.map((item) => `
      <tr>
        <td>${esc(item.productName)}</td>
        <td class="num">${Number(item.quantity)}</td>
        <td class="num">${money(Number(item.unitPriceLyd))}</td>
        <td class="num">${money(Number(item.lineTotalLyd))}</td>
      </tr>`).join('');

  const timeline = (data.timeline || []).map((entry) => {
    const when = new Date(entry.createdAt);
    const label = STATUS_LABELS[entry.status] || entry.status;
    return `<li><span class="dot"></span><strong>${esc(label)}</strong> — <time>${isNaN(when.getTime()) ? esc(entry.createdAt) : when.toLocaleString('ar-LY')}</time></li>`;
  }).join('');

  const addressText = data.address && typeof data.address === 'object'
    ? String((data.address as { addressText?: string }).addressText || '')
    : '';

  return `<!doctype html>
<html lang="ar" dir="rtl">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>فاتورة الطلب #${esc(data.orderNumber)}</title>
<style>
  :root { --gold:#D5AD63; --ink:#15151c; --muted:#6b6b7b; --line:#e6e2d8; }
  * { box-sizing:border-box; }
  body { margin:0; padding:24px; background:#f6f4ef; color:var(--ink); font-family:"Segoe UI",Tahoma,Arial,sans-serif; line-height:1.6; }
  .sheet { max-width:760px; margin:0 auto; background:#fff; border:1px solid var(--line); border-radius:14px; padding:32px; }
  header { display:flex; justify-content:space-between; align-items:flex-start; border-bottom:3px solid var(--gold); padding-bottom:16px; margin-bottom:20px; }
  .brand { font-size:26px; font-weight:800; letter-spacing:4px; color:var(--gold); }
  .brand small { display:block; font-size:12px; letter-spacing:0; color:var(--muted); font-weight:600; }
  .meta { text-align:left; font-size:13px; color:var(--muted); }
  .meta strong { color:var(--ink); font-size:15px; }
  .badges { margin:12px 0 20px; }
  .badge { display:inline-block; margin-inline-start:6px; padding:3px 10px; border-radius:999px; background:#f4ecdc; border:1px solid var(--line); font-size:12px; }
  .bill { display:flex; justify-content:space-between; gap:16px; flex-wrap:wrap; margin-bottom:18px; font-size:14px; }
  table { width:100%; border-collapse:collapse; font-size:14px; }
  th, td { padding:9px 10px; border-bottom:1px solid var(--line); text-align:right; }
  th { background:#faf7f0; font-size:13px; }
  .num { text-align:center; font-variant-numeric:tabular-nums; }
  .totals { margin-top:14px; margin-inline-start:auto; width:min(320px,100%); font-size:14px; }
  .totals div { display:flex; justify-content:space-between; padding:5px 0; }
  .totals .grand { border-top:2px solid var(--ink); margin-top:6px; padding-top:8px; font-weight:800; font-size:17px; color:var(--gold); }
  h3 { margin:26px 0 8px; font-size:15px; }
  ul.timeline { list-style:none; margin:0; padding:0; font-size:13px; }
  ul.timeline li { padding:5px 0 5px 0; border-inline-start:2px solid var(--gold); padding-inline-start:12px; margin-inline-start:4px; }
  .gift { background:#fdf8ee; border:1px dashed var(--gold); border-radius:10px; padding:10px 14px; font-size:13px; margin-top:14px; white-space:pre-wrap; }
  footer { margin-top:26px; padding-top:12px; border-top:1px solid var(--line); font-size:12px; color:var(--muted); text-align:center; }
  .actions { max-width:760px; margin:14px auto 0; text-align:center; }
  .actions button { background:var(--ink); color:#fff; border:0; border-radius:10px; padding:10px 26px; font-size:15px; cursor:pointer; }
  @media print { body { background:#fff; padding:0; } .sheet { border:0; padding:12px; } .actions { display:none; } }
</style>
</head>
<body>
<div class="sheet">
  <header>
    <div class="brand">LUNZERA<small>فاتورة الطلب — Order Invoice</small></div>
    <div class="meta">
      <div>رقم الطلب: <strong>#${esc(data.orderNumber)}</strong></div>
      <div>التاريخ: <strong>${new Date(data.createdAt).toLocaleString('ar-LY')}</strong></div>
    </div>
  </header>

  <div class="badges">
    <span class="badge">الحالة: ${esc(STATUS_LABELS[data.status] || data.status)}</span>
    <span class="badge">الدفع: ${esc(data.paymentMethod || '—')}</span>
    <span class="badge">حالة الدفع: ${data.paymentStatus === 'paid' ? 'مدفوع' : esc(data.paymentStatus || 'غير مدفوع')}</span>
  </div>

  <div class="bill">
    <div>
      <div><strong>العميل:</strong> ${esc(data.customerName || '—')}</div>
      ${data.customerPhone ? `<div><strong>الهاتف:</strong> ${esc(data.customerPhone)}</div>` : ''}
      ${addressText ? `<div><strong>العنوان:</strong> ${esc(addressText)}</div>` : ''}
      ${data.couponCode ? `<div><strong>كوبون:</strong> ${esc(data.couponCode)}</div>` : ''}
    </div>
    <div class="meta">عملة: الدينار الليبي (LYD)</div>
  </div>

  <table>
    <thead>
      <tr><th>المنتج</th><th class="num">الكمية</th><th class="num">سعر الوحدة</th><th class="num">الإجمالي</th></tr>
    </thead>
    <tbody>${rows || `<tr><td colspan="4" class="num">لا توجد منتجات</td></tr>`}</tbody>
  </table>

  <div class="totals">
    <div><span>المجموع الفرعي</span><span>${money(data.subtotalLyd)}</span></div>
    <div><span>رسوم التوصيل</span><span>${money(data.deliveryFeeLyd)}</span></div>
    ${Number(data.giftWrapFeeLyd || 0) > 0 ? `<div><span>تغليف الهدية</span><span>${money(Number(data.giftWrapFeeLyd))}</span></div>` : ''}
    <div><span>الخصم</span><span>- ${money(data.discountLyd)}</span></div>
    <div class="grand"><span>الإجمالي</span><span>${money(data.totalLyd)} د.ل</span></div>
  </div>

  ${data.giftMessage || data.giftWrap ? `<div class="gift">🎁 تغليف هدية${data.giftWrap ? ' (مطبّق)' : ''}${data.giftMessage ? `\n${esc(data.giftMessage)}` : ''}</div>` : ''}

  ${timeline ? `<h3>ملخص مراحل الطلب</h3><ul class="timeline">${timeline}</ul>` : ''}

  <footer>شكراً لتسوقك من LUNZERA — هذه الفاتورة صادرة إلكترونياً ولا تحتاج توقيعاً.</footer>
</div>
<div class="actions"><button type="button" onclick="window.print()">طباعة الفاتورة</button></div>
</body>
</html>`;
}
