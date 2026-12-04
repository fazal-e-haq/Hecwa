import type { Firestore } from "firebase-admin/firestore";

export interface ResolvedFoodPhoto {
  imageUrl: string;
  source: "cache" | "pexels" | "unsplash" | "wikimedia";
  query: string;
}

// v1 stored resized Wikimedia URLs that can return HTTP 400. Start a clean cache.
const CACHE_COLLECTION = "food_photo_cache_v2";
const CACHE_TTL_MS = 90 * 24 * 60 * 60 * 1000; // 90 days
const FETCH_TIMEOUT_MS = 3500;

/**
 * Normalizes a food query into a deterministic Firestore document ID slug.
 */
export function toFoodPhotoSlug(raw: string): string {
  const cleaned = raw
    .toLowerCase()
    .replace(/\([^)]*\)/g, " ")
    .replace(/[^a-z0-9]+/g, "_")
    .replace(/^_+|_+$/g, "")
    .slice(0, 64);
  return cleaned || "healthy_meal";
}

async function fetchJsonWithTimeout(
  url: string,
  headers: Record<string, string> = {}
): Promise<Record<string, unknown> | null> {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), FETCH_TIMEOUT_MS);
  try {
    const res = await fetch(url, {
      headers: {
        "User-Agent": "HecwaHealthApp/1.0 (https://hecwa-ai.web.app)",
        ...headers,
      },
      signal: controller.signal,
    });
    if (!res.ok) return null;
    return (await res.json()) as Record<string, unknown>;
  } catch {
    return null;
  } finally {
    clearTimeout(timer);
  }
}

async function fetchFromPexels(query: string): Promise<string | null> {
  const apiKey = process.env.PEXELS_API_KEY?.trim();
  if (!apiKey) return null;
  const url = `https://api.pexels.com/v1/search?query=${encodeURIComponent(
    `${query} food`
  )}&per_page=1&orientation=landscape`;
  const data = await fetchJsonWithTimeout(url, { Authorization: apiKey });
  const photos = Array.isArray(data?.photos)
    ? (data.photos as Array<Record<string, unknown>>)
    : [];
  const src = (photos[0]?.src ?? {}) as Record<string, unknown>;
  const candidate = String(src.large ?? src.medium ?? "").trim();
  return candidate.startsWith("https://") ? candidate : null;
}

async function fetchFromUnsplash(query: string): Promise<string | null> {
  const accessKey = process.env.UNSPLASH_ACCESS_KEY?.trim();
  if (!accessKey) return null;
  const url = `https://api.unsplash.com/search/photos?query=${encodeURIComponent(
    `${query} food`
  )}&per_page=1&orientation=landscape&content_filter=high`;
  const data = await fetchJsonWithTimeout(url, {
    Authorization: `Client-ID ${accessKey}`,
  });
  const results = Array.isArray(data?.results)
    ? (data.results as Array<Record<string, unknown>>)
    : [];
  const urls = (results[0]?.urls ?? {}) as Record<string, unknown>;
  const candidate = String(urls.regular ?? urls.small ?? "").trim();
  return candidate.startsWith("https://") ? candidate : null;
}

/**
 * Fetches a high-resolution, free, attribution-friendly food photograph via
 * Wikipedia REST summary (curated lead photo) or Wikimedia Commons search API.
 * Requires zero API key and covers thousands of fruits, vegetables, and South Asian dishes.
 */
async function fetchFromWikimedia(query: string): Promise<string | null> {
  const cleanTerm = query
    .replace(/\([^)]*\)/g, " ")
    .replace(/\b(fresh|whole|raw|cooked|boiled|steamed|healthy|plain|homemade|bowl|plate|food)\b/gi, " ")
    .replace(/\s+/g, " ")
    .trim();
  const primaryTerm = cleanTerm || query.trim();

  // 1. Try Wikipedia REST summary lead thumbnail first (curated & crisp)
  if (primaryTerm) {
    const wikiUrl = `https://en.wikipedia.org/api/rest_v1/page/summary/${encodeURIComponent(
      primaryTerm.replace(/\s+/g, "_")
    )}`;
    const summary = await fetchJsonWithTimeout(wikiUrl);
    const thumb = (summary?.thumbnail ?? {}) as Record<string, unknown>;
    const thumbSrc = String(thumb.source ?? "").trim();
    if (
      thumbSrc.startsWith("https://") &&
      !/\.(svg|pdf|tif|tiff)(\?|$)/i.test(thumbSrc)
    ) {
      // Wikimedia's REST thumbnail URL is already valid. Synthesizing another
      // width can return HTTP 400 for files without that rendition.
      return thumbSrc;
    }
  }

  // 2. Fallback: Wikimedia Commons image search API
  const searchQuery = encodeURIComponent(`${query} filetype:bitmap`);
  const commonsUrl =
    `https://commons.wikimedia.org/w/api.php?action=query&format=json&origin=*` +
    `&generator=search&gsrnamespace=6&gsrlimit=4&gsrsearch=${searchQuery}` +
    `&prop=imageinfo&iiprop=url|mime&iiurlwidth=720`;
  const data = await fetchJsonWithTimeout(commonsUrl);
  const pages = ((data?.query as Record<string, unknown> | undefined)?.pages ??
    {}) as Record<string, Record<string, unknown>>;

  for (const page of Object.values(pages)) {
    const infoList = Array.isArray(page.imageinfo)
      ? (page.imageinfo as Array<Record<string, unknown>>)
      : [];
    const info = infoList[0];
    if (!info) continue;
    const mime = String(info.mime ?? "").toLowerCase();
    if (!mime.startsWith("image/jpeg") && !mime.startsWith("image/png") && !mime.startsWith("image/webp")) {
      continue;
    }
    const candidate = String(info.thumburl ?? info.url ?? "").trim();
    if (candidate.startsWith("https://")) {
      return candidate;
    }
  }
  return null;
}

/**
 * Resolves a real photograph for any food, fruit, vegetable, or meal with
 * Firestore caching (`food_photo_cache/{slug}`):
 *   1. Firestore cache hit (instant, $0)
 *   2. Pexels API (if PEXELS_API_KEY env var is configured)
 *   3. Unsplash API (if UNSPLASH_ACCESS_KEY env var is configured)
 *   4. Wikimedia Commons / Wikipedia REST (free, zero API key, thousands of foods)
 */
export async function resolveFoodPhotoUrl(
  db: Firestore,
  rawQuery: string
): Promise<ResolvedFoodPhoto | null> {
  const query = rawQuery.trim();
  if (!query) return null;

  const slug = toFoodPhotoSlug(query);

  // 1. Check Firestore cache
  try {
    const doc = await db.collection(CACHE_COLLECTION).doc(slug).get();
    if (doc.exists) {
      const data = doc.data() as Record<string, unknown> | undefined;
      const cachedUrl = String(data?.imageUrl ?? "").trim();
      const updatedAt = typeof data?.updatedAt === "number" ? data.updatedAt : 0;
      if (
        cachedUrl.startsWith("https://") &&
        Date.now() - updatedAt < CACHE_TTL_MS
      ) {
        return { imageUrl: cachedUrl, source: "cache", query };
      }
    }
  } catch (err) {
    console.warn(`food_photo_cache read skipped for ${slug}:`, err);
  }

  // 2. Fetch live from configured provider chain
  let imageUrl = await fetchFromPexels(query);
  let source: ResolvedFoodPhoto["source"] = "pexels";

  if (!imageUrl) {
    imageUrl = await fetchFromUnsplash(query);
    source = "unsplash";
  }

  if (!imageUrl) {
    imageUrl = await fetchFromWikimedia(query);
    source = "wikimedia";
  }

  if (!imageUrl) return null;

  // 3. Persist to Firestore cache for all future users
  try {
    await db.collection(CACHE_COLLECTION).doc(slug).set(
      {
        slug,
        query,
        imageUrl,
        source,
        updatedAt: Date.now(),
      },
      { merge: true }
    );
  } catch (err) {
    console.warn(`food_photo_cache write skipped for ${slug}:`, err);
  }

  return { imageUrl, source, query };
}
