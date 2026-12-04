const MAPS_TEXT_SEARCH = "https://places.googleapis.com/v1/places:searchText";
const FIELD_MASK = [
  "places.id", "places.displayName", "places.formattedAddress",
  "places.addressComponents", "places.rating", "places.userRatingCount",
  "places.currentOpeningHours.openNow", "places.googleMapsUri",
  "places.nationalPhoneNumber", "places.types", "places.businessStatus",
].join(",");

interface PlaceResult {
  id?: string;
  displayName?: { text?: string };
  formattedAddress?: string;
  addressComponents?: Array<{ types?: string[]; shortText?: string }>;
  rating?: number;
  userRatingCount?: number;
  currentOpeningHours?: { openNow?: boolean };
  googleMapsUri?: string;
  nationalPhoneNumber?: string;
  businessStatus?: string;
  types?: string[];
}
interface PublicListing {
  name: string;
  address: string;
  rating?: number;
  ratingCount?: number;
  userRatingCount?: number;
  openNow?: boolean;
  phone?: string;
  mapsUrl: string;
  countryCode?: "PK";
}

function mapsSearch(query: string, placeId?: string): string {
  const url = new URL("https://www.google.com/maps/search/");
  url.searchParams.set("api", "1");
  url.searchParams.set("query", query);
  if (placeId) url.searchParams.set("query_place_id", placeId);
  return url.toString();
}

function textField(raw: unknown, max: number): string | null {
  if (typeof raw !== "string" || raw.length > max) return null;
  const text = raw.trim().replace(/ +/gu, " ");
  if (!text) return "";
  if (!/^[\p{L}\p{M}][\p{L}\p{M} .'’&-]*$/u.test(text)) return null;
  if (/\b(?:my|our|his|her|home|patient|bed|ward|diagnosis|prescription|report|symptoms?|records?|because|address)\b|مریض|نسخہ|ہوم ایڈریس/iu.test(text)) return null;
  return text;
}

function trustedMapsLink(raw: string | undefined): string | null {
  try {
    const url = new URL(raw ?? "");
    if (url.protocol !== "https:" || url.port || url.username || url.password) return null;
    if (url.hostname === "maps.google.com" || url.hostname === "maps.app.goo.gl" ||
      (url.hostname === "www.google.com" && /^\/maps(?:\/|$)/u.test(url.pathname))) return url.href;
  } catch { /* use exact Maps place ID or a public Maps search */ }
  return null;
}

const medicalTypes = new Set(["hospital", "doctor", "medical_clinic", "health", "dentist", "physiotherapist", "dental_clinic"]);
const categorySuffix = /(?:hospital|clinic|medical\s+cent(?:er|re)|ہسپتال|اسپتال|کلینک)$/iu;
const publicAcronyms = /^(?:PIMS|CMH|AKUH|NICH|NICVD|SIUT|JPMC|LRH|PICC)$/iu;

/** Side-effect-free with an injected Place fetch; call only after Firebase authentication. */
export async function findPakistanCareListings(
  raw: Record<string, unknown>,
  apiKey: string | undefined,
  requestFetch: typeof fetch = fetch,
) {
  const category = raw.facilityType === "clinic" ? "clinic" : "hospital";
  const keyword = textField(raw.publicKeyword ?? "", 80);
  const city = textField(raw.publicCity ?? "", 40);
  const acceptsName = keyword !== null && (keyword === "" ||
    (keyword.split(" ").length <= 10 && (categorySuffix.test(keyword) || publicAcronyms.test(keyword))));
  const acceptsCity = city !== null && city.split(" ").length <= 4;
  const valid = acceptsName && acceptsCity;
  const query = valid ? [keyword || category, city, "Pakistan"].filter(Boolean).join(" ") : category + " Pakistan";
  const fallback = () => ({
    source: "maps_deep_link_fallback",
    query,
    places: [{ name: "Search this on Google Maps", address: query, mapsUrl: mapsSearch(query) }],
  });
  if (!valid || !apiKey) return fallback();
  try {
    const lat = raw.lat;
    const lng = raw.lng;
    const approximateCoordinates = typeof lat === "number" && typeof lng === "number" &&
      Number.isFinite(lat) && Number.isFinite(lng) &&
      lat >= 23.5 && lat <= 37.2 && lng >= 60.8 && lng <= 78.1;
    const response = await requestFetch(MAPS_TEXT_SEARCH, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "X-Goog-Api-Key": apiKey,
        "X-Goog-FieldMask": FIELD_MASK,
      },
      body: JSON.stringify({
        textQuery: query,
        pageSize: 8,
        regionCode: "PK",
        ...(approximateCoordinates ? {
          locationBias: { circle: { center: { latitude: lat, longitude: lng }, radius: 15000 } },
        } : {}),
      }),
      signal: AbortSignal.timeout(6500),
    });
    if (!response.ok) return fallback();
    const data = await response.json() as { places?: PlaceResult[] };
    const places: PublicListing[] = [];
    const seen = new Set<string>();
    for (const p of Array.isArray(data?.places) ? data.places.slice(0, 8) : []) {
      const name = typeof p?.displayName?.text === "string" ? p.displayName.text.trim() : "";
      const address = typeof p?.formattedAddress === "string" ? p.formattedAddress.trim() : "";
      const verifiedCountry = p?.addressComponents?.some((part) => part?.shortText?.toUpperCase() === "PK" &&
        part.types?.includes("country"));
      const isMedical = p?.types?.some((type) => medicalTypes.has(type));
      if (!name || !address || !verifiedCountry || !isMedical || p.businessStatus === "CLOSED_PERMANENTLY") continue;
      const key = typeof p.id === "string" && p.id ? p.id : `${name}|${address}`;
      if (seen.has(key)) continue;
      seen.add(key);
      const count = typeof p.userRatingCount === "number" && Number.isInteger(p.userRatingCount) && p.userRatingCount > 0
        ? p.userRatingCount : undefined;
      places.push({
        name, address, countryCode: "PK",
        ...(typeof p.rating === "number" && p.rating >= 1 && p.rating <= 5 ? { rating: p.rating } : {}),
        ...(count !== undefined ? { ratingCount: count, userRatingCount: count } : {}),
        ...(typeof p.currentOpeningHours?.openNow === "boolean" ? { openNow: p.currentOpeningHours.openNow } : {}),
        ...(typeof p.nationalPhoneNumber === "string" && p.nationalPhoneNumber.trim() ? { phone: p.nationalPhoneNumber.trim() } : {}),
        mapsUrl: trustedMapsLink(p.googleMapsUri) ??
          mapsSearch(`${name} ${address}`, typeof p.id === "string" ? p.id : undefined),
      });
      if (places.length >= 3) break;
    }
    return places.length ? { source: "google_places_v1", query, places } : fallback();
  } catch {
    return fallback();
  }
}
