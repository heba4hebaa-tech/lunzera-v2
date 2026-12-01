/**
 * Dynamic customer segments (M5). No table: each segment compiles to a SQL
 * fragment evaluated against the `u` alias of the `users` table.
 */
export const SEGMENT_KEYS = ['vip', 'new', 'at_risk', 'dormant', 'repeat'] as const;
export type SegmentKey = (typeof SEGMENT_KEYS)[number];

const DELIVERED_SPEND = `COALESCE(SUM(o.total_lyd) FILTER (WHERE o.status='delivered'),0)`;

const CLAUSES: Readonly<Record<SegmentKey, string>> = {
  // أعلى 10% إنفاقاً أو إنفاق تجاوز 5000 د.ل (مع وجود طلب واحد على الأقل).
  vip: `u.id IN (
      SELECT s.customer_id FROM (
        SELECT o.customer_id, ${DELIVERED_SPEND} AS spend FROM orders o GROUP BY o.customer_id
      ) s
      WHERE s.spend > 5000 OR s.spend >= COALESCE((
        SELECT PERCENTILE_CONT(0.9) WITHIN GROUP (ORDER BY s2.spend) FROM (
          SELECT ${DELIVERED_SPEND} AS spend FROM orders o2 GROUP BY o2.customer_id
        ) s2
      ), 0)
    )`,
  new: `u.created_at >= NOW() - interval '30 days'`,
  at_risk: `EXISTS (SELECT 1 FROM orders o WHERE o.customer_id = u.id)
    AND NOT EXISTS (SELECT 1 FROM orders o2 WHERE o2.customer_id = u.id AND o2.created_at >= NOW() - interval '60 days')
    AND EXISTS (SELECT 1 FROM orders o3 WHERE o3.customer_id = u.id AND o3.created_at < NOW() - interval '60 days')`,
  dormant: `EXISTS (SELECT 1 FROM orders o WHERE o.customer_id = u.id)
    AND NOT EXISTS (SELECT 1 FROM orders o2 WHERE o2.customer_id = u.id AND o2.created_at >= NOW() - interval '90 days')`,
  repeat: `(SELECT COUNT(*) FROM orders o WHERE o.customer_id = u.id) >= 3`,
};

export function isSegmentKey(value: unknown): value is SegmentKey {
  return typeof value === 'string' && (SEGMENT_KEYS as readonly string[]).includes(value);
}

/** Compiles a segment into `{clause, params}` for a query whose users alias is `u`. */
export function buildSegmentFilter(segment: string | undefined | null): { clause: string; params: unknown[] } | null {
  if (!segment) return null;
  if (!isSegmentKey(segment)) return null;
  return { clause: CLAUSES[segment], params: [] };
}
