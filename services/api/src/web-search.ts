import Exa from 'exa-js';

// Optional Exa web search. The key stays on the server; clients never see it.
export function webSearchConfigured(): boolean {
  return Boolean(process.env.EXA_API_KEY);
}

export interface WebSearchHit {
  title: string | null;
  url: string;
  publishedDate: string | null;
  highlights: string[];
}

export interface WebSearchResult {
  query: string;
  results: WebSearchHit[];
}

const MAX_RESULTS = 10;

// Returns null when EXA_API_KEY is missing so callers can answer 503 without leaking the key.
export async function searchWeb(query: string, numResults = 5): Promise<WebSearchResult | null> {
  const apiKey = process.env.EXA_API_KEY;
  const trimmed = query.trim();
  if (!apiKey || !trimmed) return null;
  const exa = new Exa(apiKey);
  const limit = Math.min(Math.max(Math.trunc(numResults) || 5, 1), MAX_RESULTS);
  const response = await exa.search(trimmed, {
    type: 'auto',
    numResults: limit,
    contents: { highlights: true }
  });
  return {
    query: trimmed,
    results: (response.results || []).map((item) => ({
      title: item.title || null,
      url: item.url,
      publishedDate: item.publishedDate || null,
      highlights: item.highlights || []
    }))
  };
}
