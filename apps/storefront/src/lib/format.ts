// أدوات التنسيق والصور.

import type { ProductImage } from './types';

/** تحويل قيمة نقدية إلى نص "12.500 د.ل" */
export function formatLyd(amount: number): string {
  return `${Number(amount || 0).toFixed(3)} د.ل`;
}

/** استخراج رابط الصورة من صيغ الـAPI المختلفة (string | {url} | {media_url}). */
export function imgUrl(img?: ProductImage | null): string | null {
  if (!img) return null;
  if (typeof img === 'string') return img;
  return img.url || img.media_url || null;
}

/** رابط مطلق للصور القادمة من الـAPI النسبي (/api/media/...). */
export function absUrl(url?: string | null): string | undefined {
  if (!url) return undefined;
  if (/^https?:\/\//i.test(url)) return url;
  const base = (process.env.NEXT_PUBLIC_API_URL || 'http://localhost:4000/api').replace(/\/api\/?$/, '');
  return base + url;
}

export function formatDate(value?: string | null): string {
  if (!value) return '';
  try {
    return new Date(value).toLocaleString('ar-LY', {
      year: 'numeric',
      month: 'short',
      day: 'numeric',
      hour: '2-digit',
      minute: '2-digit',
    });
  } catch {
    return value;
  }
}

/** تسمية حالة الطلب بالعربية. */
export const STATUS_LABELS: Record<string, string> = {
  pending: 'قيد الانتظار',
  confirmed: 'مؤكد',
  processing: 'قيد التجهيز',
  picked_up: 'تم استلامه',
  shipped: 'تم الشحن',
  out_for_delivery: 'خرج للتوصيل',
  arrived: 'وصل المندوب',
  delivered: 'تم التوصيل',
  completed: 'مكتمل',
  cancelled: 'ملغي',
  refunded: 'مسترد',
};

export function statusLabel(status: string): string {
  return STATUS_LABELS[status] || status;
}

/** تسمية طريقة الدفع بالعربية. */
export function paymentLabel(method?: string | null): string {
  switch (method) {
    case 'cash_on_delivery':
      return 'الدفع عند الاستلام';
    case 'card_on_delivery':
      return 'بطاقة عند الاستلام';
    case 'online':
      return 'دفع إلكتروني';
    default:
      return method || '—';
  }
}
