'use client';

/**
 * Helper API مشترك لكل صفحات لوحة الإدارة.
 * يبني على نفس نمط الصفحات القائمة: fetch + Bearer token من sessionStorage
 * ورسائل أخطاء بالعربية من الـAPI.
 */

export const API =
  process.env.NEXT_PUBLIC_API_URL ||
  process.env.NEXT_PUBLIC_LUNZERA_API_URL ||
  (process.env.NODE_ENV === 'production' ? 'https://lunzera-api-v2.onrender.com/api' : 'http://localhost:4000/api');

export const TOKEN_KEY = 'lunzera-admin-token';

export function getToken(): string {
  if (typeof window === 'undefined') return '';
  try {
    return sessionStorage.getItem(TOKEN_KEY) ?? '';
  } catch {
    return '';
  }
}

export type ApiOptions = RequestInit & { token?: string };

/** نداء API مُصادَق عليه — يرمي Error برسالة عربية عند فشل الطلب. */
export async function api<T = any>(path: string, options: ApiOptions = {}): Promise<T> {
  const { token, headers, ...init } = options;
  const r = await fetch(API + path, {
    ...init,
    headers: {
      'Content-Type': 'application/json',
      Accept: 'application/json',
      Authorization: `Bearer ${token ?? getToken()}`,
      ...(headers || {}),
    },
  });
  const d: any = await r.json().catch(() => ({}));
  if (!r.ok) throw new Error(d?.message || 'تعذر تنفيذ الطلب');
  return d as T;
}

/** يعيد أول مفتاح من القائمة يمثّل مصفوفة في الاستجابة (لتفاوت أسماء الحقول). */
export function listOf<T = any>(data: any, ...keys: string[]): T[] {
  for (const k of keys) if (Array.isArray(data?.[k])) return data[k] as T[];
  return [];
}

/** يقرأ أول مفتاح موجود من الاستجابة. */
export function pickOf<T = any>(data: any, ...keys: string[]): T | undefined {
  for (const k of keys) if (data?.[k] !== undefined && data[k] !== null) return data[k] as T;
  return undefined;
}

export const money = (v: unknown, digits = 3) => `${Number(v || 0).toFixed(digits)} د.ل`;
