import { z } from 'zod';

/** Events accepted by POST /api/analytics/events (public, tiny payloads). */
export const ANALYTICS_EVENT_TYPES = ['view', 'product_add', 'cart_start', 'checkout_start', 'order_complete'] as const;
export type AnalyticsEventType = (typeof ANALYTICS_EVENT_TYPES)[number];

export const analyticsEventSchema = z.object({
  sessionId: z.string().trim().min(6).max(64),
  eventType: z.enum(ANALYTICS_EVENT_TYPES),
  path: z.string().trim().max(300).optional(),
  productId: z.string().uuid().optional(),
  orderId: z.string().uuid().optional(),
  meta: z.record(z.unknown()).optional(),
});

export type AnalyticsEvent = z.infer<typeof analyticsEventSchema>;

/** Returns the parsed event or null when the payload is invalid/oversized. */
export function parseAnalyticsEvent(body: unknown): AnalyticsEvent | null {
  const parsed = analyticsEventSchema.safeParse(body);
  if (!parsed.success) return null;
  const meta = parsed.data.meta || {};
  if (Object.keys(meta).length > 12) return null;
  return parsed.data;
}
