import assert from "node:assert/strict";
import test from "node:test";
import { findPakistanCareListings } from "./pakistanCareDirectory";

const country = (shortText: string) => [{ types: ["country"], shortText }];
const listing = {
  id: "knownPlace", displayName: { text: "Test Care Hospital" },
  formattedAddress: "Fixture Road, Rawalpindi", types: ["hospital"],
  addressComponents: country("PK"), rating: 4.5, userRatingCount: 12,
  currentOpeningHours: { openNow: false }, nationalPhoneNumber: "000-0000000",
  googleMapsUri: "https://maps.google.com/?cid=42",
};

test("directory query sends public name/city only and verifies Pakistan results and metadata", async () => {
  const result = await findPakistanCareListings({
    publicKeyword: "Test Care Hospital", publicCity: "Rawalpindi",
    profileId: "private-profile", note: "private health note", history: ["private"],
  }, "test", async (url, options) => {
    assert.equal(url, "https://places.googleapis.com/v1/places:searchText");
    assert.deepEqual(JSON.parse(String(options?.body)), {
      textQuery: "Test Care Hospital Rawalpindi Pakistan", pageSize: 8, regionCode: "PK",
    });
    return Response.json({ places: [
      { ...listing, id: "out-of-country", addressComponents: country("IN") },
      { ...listing, id: "unverified-country", addressComponents: undefined },
      { ...listing, id: "closed", businessStatus: "CLOSED_PERMANENTLY" },
      { ...listing, id: "irrelevant", types: ["restaurant"] },
      listing, listing,
    ] });
  });
  assert.equal(result.source, "google_places_v1");
  assert.deepEqual(result.places, [{
    name: "Test Care Hospital", address: "Fixture Road, Rawalpindi",
    countryCode: "PK", rating: 4.5, ratingCount: 12, userRatingCount: 12,
    openNow: false, phone: "000-0000000", mapsUrl: "https://maps.google.com/?cid=42",
  }]);
});

test("missing fields are omitted and an unsafe link becomes a Maps link for the exact place id", async () => {
  const result = await findPakistanCareListings({ publicCity: "Karachi" }, "test", async () =>
    Response.json({ places: [{
      ...listing, rating: 0, userRatingCount: 0, currentOpeningHours: {},
      nationalPhoneNumber: undefined, googleMapsUri: "https://www.google.com.evil.example/maps",
    }] }));
  const place = result.places[0];
  assert.equal("rating" in place || "openNow" in place || "ratingCount" in place || "phone" in place, false);
  assert.equal(new URL(place.mapsUrl).searchParams.get("query_place_id"), "knownPlace");
});

test("private or failed directory requests never fabricate a place, rating or opening status", async () => {
  let called = false;
  const result = await findPakistanCareListings({
    publicKeyword: "my prescription hospital", publicCity: "private address",
  }, "test", async () => { called = true; return Response.json(null); });
  assert.equal(called, false);
  assert.equal(result.source, "maps_deep_link_fallback");
  assert.equal(result.query, "hospital Pakistan");
  const failed = await findPakistanCareListings({ publicCity: "Lahore" }, "test", async () =>
    new Response("unavailable", { status: 503 }));
  assert.equal(failed.source, "maps_deep_link_fallback");
  assert.equal("openNow" in failed.places[0] || "rating" in failed.places[0], false);
  assert.equal(new URL(failed.places[0].mapsUrl).searchParams.get("query"), "hospital Lahore Pakistan");
});
