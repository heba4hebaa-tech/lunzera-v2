// عميل الـAPI الموحّد لمتجر LUNZERA — نفس مفتاحات جلسة shop_mobile
// (lunzera_auth_token / lunzera_auth_user) حتى تتشارك الويب والتطبيق الجلسة.

export const API_BASE: string =
  process.env.NEXT_PUBLIC_API_URL ||
  (process.env.NODE_ENV === 'production'
    ? 'https://lunzera-api-v2.onrender.com/api'
    : 'http://localhost:4000/api');

// مفاتيح مطابقة لـ shop_mobile (SharedPreferences / FlutterSecureStorage).
export const TOKEN_KEY = 'lunzera_auth_token';
export const USER_KEY = 'lunzera_auth_user';
export const REMEMBER_KEY = 'lunzera_remember';
export const CART_KEY = 'lunzera_cart_items';
export const FAVORITES_KEY = 'lunzera_favorites';

export type SessionUser = {
  id: string;
  fullName?: string | null;
  phone?: string | null;
  email?: string | null;
  userType?: string | null;
};

export type ApiRequest = {
  method?: 'GET' | 'POST' | 'PUT' | 'PATCH' | 'DELETE';
  body?: unknown;
  auth?: boolean;
  headers?: Record<string, string>;
  signal?: AbortSignal;
};

export function getToken(): string | null {
  if (typeof window === 'undefined') return null;
  try {
    return window.localStorage.getItem(TOKEN_KEY);
  } catch {
    return null;
  }
}

export function getUser(): SessionUser | null {
  if (typeof window === 'undefined') return null;
  try {
    const raw = window.localStorage.getItem(USER_KEY);
    return raw ? (JSON.parse(raw) as SessionUser) : null;
  } catch {
    return null;
  }
}

export function saveSession(token: string, user: SessionUser): void {
  try {
    window.localStorage.setItem(TOKEN_KEY, token);
    window.localStorage.setItem(USER_KEY, JSON.stringify(user));
    window.localStorage.setItem(REMEMBER_KEY, 'true');
  } catch {
    /* ignore */
  }
}

export function clearSession(): void {
  try {
    window.localStorage.removeItem(TOKEN_KEY);
    window.localStorage.removeItem(USER_KEY);
    window.localStorage.removeItem(REMEMBER_KEY);
  } catch {
    /* ignore */
  }
}

/** طلب JSON مع Bearer token اختياري — يرمي Error برسالة عربية عند الفشل. */
export async function api<T = Record<string, unknown>>(
  path: string,
  req: ApiRequest = {}
): Promise<T> {
  const headers: Record<string, string> = {
    Accept: 'application/json',
    ...req.headers,
  };
  if (req.body !== undefined) headers['Content-Type'] = 'application/json';
  const useAuth = req.auth ?? Boolean(getToken());
  const token = getToken();
  if (useAuth && token) headers.Authorization = `Bearer ${token}`;

  let res: Response;
  try {
    res = await fetch(API_BASE + path, {
      method: req.method || 'GET',
      headers,
      body: req.body !== undefined ? JSON.stringify(req.body) : undefined,
      signal: req.signal,
    });
  } catch {
    throw new Error('تعذر الاتصال بالخادم. تحقق من اتصالك بالإنترنت.');
  }

  const data = (await res.json().catch(() => ({}))) as Record<string, unknown>;
  if (!res.ok || data.success === false) {
    throw new Error(
      typeof data.message === 'string' && data.message
        ? data.message
        : 'حدث خطأ غير متوقع، حاول مرة أخرى.'
    );
  }
  return data as T;
}

/** إنشاء UUID لمفتاح idempotency لكل جلسة checkout. */
export function uuid(): string {
  if (typeof crypto !== 'undefined' && 'randomUUID' in crypto) {
    return crypto.randomUUID();
  }
  return 'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'.replace(/[xy]/g, (c) => {
    const r = (Math.random() * 16) | 0;
    const v = c === 'x' ? r : (r & 0x3) | 0x8;
    return v.toString(16);
  });
}
