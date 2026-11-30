export type DeliveryZone = { name: string; fee: number; keywords: string[] };

/** Parseper-zone delivery pricing from app_settings.general. */
export function parseDeliveryZones(value: unknown): DeliveryZone[] {
  const raw = Array.isArray(value) ? value : [];
  const zones: DeliveryZone[] = [];
  for (const item of raw) {
    if (!item || typeof item !== 'object') continue;
    const r = item as Record<string, unknown>;
    const name = String(r.name ?? r.label ?? '').trim();
    const fee = Number(r.feeLyd ?? r.fee ?? r.price ?? 0);
    if (!name || !Number.isFinite(fee) || fee < 0) continue;
    const keywordsRaw = r.keywords ?? r.keyword ?? '';
    const keywords = (Array.isArray(keywordsRaw) ? keywordsRaw : String(keywordsRaw).split(/[,|،]/))
      .map((k) => String(k).trim().toLowerCase()).filter(Boolean);
    zones.push({ name, fee, keywords });
  }
  return zones;
}

/** First matching zone wins; a zone with no keywords acts as the default/fallback. */
export function priceDelivery(zones: DeliveryZone[], addressText: string, fallbackFee: number): { fee: number; zone: string } {
  const text = String(addressText || '').toLowerCase();
  for (const z of zones) {
    if (z.keywords.length && z.keywords.some((k) => text.includes(k))) return { fee: z.fee, zone: z.name };
  }
  const fallback = zones.find((z) => z.keywords.length === 0);
  if (fallback) return { fee: fallback.fee, zone: fallback.name };
  return { fee: Math.max(0, fallbackFee || 0), zone: '' };
}
