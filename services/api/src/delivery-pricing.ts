export type DeliveryZone = {
  name: string;
  fee: number;
  keywords: string[];
  lat?: number;
  lng?: number;
  radiusKm?: number;
};

export type GeoPoint = { lat: number; lng: number };

/** Parse per-zone delivery pricing from app_settings.general. */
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
    const lat = Number(r.lat ?? r.latitude);
    const lng = Number(r.lng ?? r.longitude);
    const radiusKm = Number(r.radiusKm ?? r.radius);
    zones.push({
      name, fee, keywords,
      lat: Number.isFinite(lat) && lat !== 0 ? lat : undefined,
      lng: Number.isFinite(lng) && lng !== 0 ? lng : undefined,
      radiusKm: Number.isFinite(radiusKm) && radiusKm > 0 ? radiusKm : undefined,
    });
  }
  return zones;
}

function distanceKm(a: GeoPoint, b: GeoPoint): number {
  const R = 6371;
  const dLat = ((b.lat - a.lat) * Math.PI) / 180;
  const dLng = ((b.lng - a.lng) * Math.PI) / 180;
  const la1 = (a.lat * Math.PI) / 180;
  const la2 = (b.lat * Math.PI) / 180;
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(la1) * Math.cos(la2) * Math.sin(dLng / 2) ** 2;
  return 2 * R * Math.asin(Math.sqrt(h));
}

/** GPS-first when enabled and coordinates exist, then keyword matching, then default zone. */
export function priceDelivery(
  zones: DeliveryZone[],
  addressText: string,
  fallbackFee: number,
  point?: GeoPoint | null,
  geoEnabled = false,
): { fee: number; zone: string } {
  if (geoEnabled && point && Number.isFinite(point.lat) && Number.isFinite(point.lng)) {
    for (const z of zones) {
      if (z.lat != null && z.lng != null && z.radiusKm != null) {
        if (distanceKm(point, { lat: z.lat, lng: z.lng }) <= z.radiusKm) return { fee: z.fee, zone: z.name };
      }
    }
  }
  const text = String(addressText || '').toLowerCase();
  for (const z of zones) {
    if (z.keywords.length && z.keywords.some((k) => text.includes(k))) return { fee: z.fee, zone: z.name };
  }
  const fallback = zones.find((z) => z.keywords.length === 0);
  if (fallback) return { fee: fallback.fee, zone: fallback.name };
  return { fee: Math.max(0, fallbackFee || 0), zone: '' };
}

/** Apply a per-customer rule to the zone fee. */
export function applyCustomerRule(
  zoneFee: number,
  rule: { mode: string; value: number } | null,
): { customerFee: number; courierFee: number } {
  const courierFee = Math.max(0, zoneFee);
  if (!rule) return { customerFee: courierFee, courierFee };
  if (rule.mode === 'full') return { customerFee: courierFee, courierFee };
  if (rule.mode === 'percent') {
    const pct = Math.min(100, Math.max(0, Number(rule.value) || 0));
    return { customerFee: Number(((courierFee * pct) / 100).toFixed(3)), courierFee };
  }
  return { customerFee: Math.min(courierFee, Math.max(0, Number(rule.value) || 0)), courierFee };
}
