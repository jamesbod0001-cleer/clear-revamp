# Storefront Seller Support Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let a seller brand, edit, fill, share and be found with their shop, with Ava and small page notes guiding them.

**Architecture:** Backend rules live as pure functions in `amplify/functions/shared/*.ts`, wired into `storefront-action` (seller actions) and the two search entry points (`growth-action`, `public-lookup`). The Flutter app (`apps/cleer_user`) gets one new Edit shop page, an Import page, a Share-with-contacts page, an Ava coach sheet, a `PageNote` kit widget and a regrouped Business tools screen. AI calls go through `meteredInference` and always have a non-AI fallback.

**Tech Stack:** Amplify Gen 2 (TypeScript, `tsx --test`), Bedrock Claude Haiku via `@anthropic-ai/bedrock-sdk`, Flutter (Riverpod, kit widgets in `ui/common/cleer_kit.dart`), ARB strings in `app_en.arb`.

**Spec:** `docs/superpowers/specs/2026-12-14-storefront-seller-support-design.md`

## Global Constraints

- Testing only. Never touch production. One pull request per phase to remote `revamp`, stacked in phase order; the owner merges.
- Cleer absorbs no cost: every AI call uses `meteredInference` with pool `LISTING` (labels, import, coach) or `SEARCH` (search understanding, pruning). When it throws or the budget is spent, the feature falls back and never blocks the seller or the buyer.
- AI never adds a detail the seller did not give or the picture does not show. Numbers, sizes, brands and model numbers in output must appear in the input.
- Nothing is published without the seller tapping Publish.
- Every flow finishes in a browser.
- New schema fields: exactly `Storefront.nameChangedAt` and `Listing.searchWords`. Run `npm run typecheck:backend` after adding each.
- Blue theme, `AppColors`, kit widgets, no navy backgrounds, plain words. New strings in `app_en.arb` only.
- Dismissals are stored with `FlutterSecureStorage`.
- Values: shop name 3–40 characters; name change once every 30 days; Ava asks at most 5 follow-up questions; import at most 10 pictures a time and 30 drafts a day; `searchWords` at most 300 characters.
- Commands: `npm run typecheck:backend`, `npm run test:backend`, `cd apps/cleer_user && flutter analyze && flutter test`.

## Review Focus

1. A seller opens a shop in a browser without sharing location: the shop must still get an area and appear in Find (Task 4 test `create with a listed area sets the map cell`).
2. The AI budget is spent mid-day: saving a listing, importing and searching must still work (Tasks 5, 6, 9 tests named `… when AI is unavailable`).
3. A buyer searches "iPhone 13": an iPhone 12 must never appear as exact or similar (Task 6 test `similar never crosses a model number`).
4. A picture that is not a product (a selfie, a chat with phone numbers): import returns a draft with no invented price and with phone numbers and links stripped (Task 9 test).
5. A seller pastes numbers in mixed formats (`0803…`, `+234…`, with spaces) in Share with contacts on iPhone Safari: all open a correct WhatsApp link (Task 11 test).

---

## Phase 1: Shop picture and Edit shop (branch `feat/shop-picture-edit`)

### Task 1: Name and logo rules on the server

**Files:**
- Create: `amplify/functions/shared/shop-details.ts`, `amplify/functions/shared/shop-details.test.ts`
- Modify: `amplify/functions/shared/rules.ts` (add `storefront: { nameMin: 3, nameMax: 40, nameChangeDays: 30 }`), `amplify/data/models/storefront.ts` (add `nameChangedAt: a.datetime()`), `amplify/functions/shared/upload-ownership.ts`, `amplify/functions/storefront-action/handler.ts` (`create`, `update`)

**Interfaces:**
- Produces: `cleanShopName(raw: unknown): string` (throws `INVALID_NAME` outside 3–40 after `cleanUserText`); `nameChange(store: { name: string; nameChangedAt?: string | null }, next: string, now: string): { changed: boolean; nextAllowedAt: string | null }` (throws `NAME_CHANGE_WAIT` with the date when inside 30 days); `assertShopLogo(client, userId, logo: unknown): Promise<{ key: string } | null>` (null clears; key must sit under `storefronts/{identityId}/`); `update` returns the store with `nameChangedAt`.

- [ ] Test: `cleanShopName('  Kemi  Hair 0803 123 4567 ')` is `'Kemi Hair'`; `'ab'` and a 41-character name throw `INVALID_NAME`.
- [ ] Test: `nameChange` with the same name is `changed: false`; a first change (no `nameChangedAt`) is allowed; a change 29 days after the last throws `NAME_CHANGE_WAIT`; 30 days after is allowed.
- [ ] Test: `assertShopLogo` rejects `storefronts/other-identity/logo/a.jpg` and `../` keys, accepts `storefronts/<own>/logo/a.jpg`, returns null for null.
- [ ] Run tests, see them fail; implement; run again, pass.
- [ ] Wire: `create` uses `cleanShopName` (default name kept when none sent); `update` runs `cleanShopName` + `nameChange` when `name` is present, sets `nameChangedAt` on a real change, runs `assertShopLogo` when `logo` is present, trims `instagram` to a handle (`@` and URL stripped, ≤30 characters, `[A-Za-z0-9._]`).
- [ ] `npm run typecheck:backend && npm run test:backend`; commit.

### Task 2: Shop picture in the app

**Files:**
- Modify: `packages/cleer_core/lib/models/v5/v5_models.dart` (`Storefront.logoKey`, `nameChangedAt`), `apps/cleer_user/lib/ui/storefront/widgets/storefront_shared.dart` (`StoreHeader`), `seller_card_screen.dart`, `business/tools/real_promote.dart`, `nearby_storefronts_screen.dart` (result card), `amplify/functions/shared/nearby-storefronts.ts` (return `logo: shop.logo?.key ?? null`)
- Create: `apps/cleer_user/lib/ui/storefront/widgets/shop_avatar.dart`
- Test: `apps/cleer_user/test/shop_avatar_test.dart`

**Interfaces:**
- Produces: `ShopAvatar({required String name, String? logoKey, double size = 56, VoidCallback? onEdit})`: shows the image from storage when `logoKey` is set, initials otherwise, and a small camera badge when `onEdit` is given.

- [ ] Test: with `logoKey: null` the initials "KH" show for "Kemi Hair"; with `onEdit` a camera icon is found and tapping calls it; an image load error falls back to initials.
- [ ] Implement; replace the initials circles in the four places; `flutter test test/shop_avatar_test.dart`; commit.

### Task 3: Edit shop page

**Files:**
- Create: `apps/cleer_user/lib/ui/storefront/widgets/edit_shop_screen.dart`
- Modify: `my_storefront_screen.dart` (remove `StoreDetailsSheet`, About tab Edit and header avatar open the page), `routing/routes.dart` (`/profile/storefront/edit`), `app_en.arb`
- Test: `apps/cleer_user/test/edit_shop_test.dart`

**Interfaces:**
- Consumes: `ShopAvatar`, `pickAndUploadPhotos(scope: 'logo', folder: 'storefronts')`, storefront action `update`.
- Produces: `EditShopScreen({required Storefront store})`; route `EditShopRoute`.

- [ ] Test: fields shown are picture, name, bio, city or area, hours, WhatsApp, Instagram, delivery, returns, pickup address; a name changed less than 30 days ago shows the field read-only with "You can change the name again on <date>"; Save sends only changed fields; a `NAME_CHANGE_WAIT` error shows its message.
- [ ] Implement; `flutter analyze && flutter test`; commit; open PR 1.

## Phase 2: Find a product (branch `feat/find-nearby-similar`, on Phase 1)

### Task 4: Every shop has an area

**Files:**
- Create: `amplify/functions/shared/shop-area.ts`, `amplify/functions/shared/shop-area.test.ts`
- Modify: `storefront-action/handler.ts` (`create`, `update` city), `my_storefront_screen.dart` (`_CreateStore` uses the places picker from `ng_places.dart`), `nearby-storefronts.ts` (`cityVariants`)

**Interfaces:**
- Produces: `shopArea(input: { city?: unknown; latitude?: unknown; longitude?: unknown }): { city: string | null; nearbyLatitude: number | null; nearbyLongitude: number | null; geoCell: string | null }`; `placeKeys(raw: string): string[]` (each comma part and the whole, cleaned: `'Lekki Phase 1, Lagos'` → `['lekki phase 1 lagos', 'lekki phase 1', 'lagos']`).
- `create` requires a city (`AREA_REQUIRED`, "Choose your shop's area.") and saves the map point when one is sent. `cityVariants` uses `placeKeys` so a buyer's "Lekki Phase 1, Lagos" queries each part.

- [ ] Test `create with a listed area sets the map cell`: `shopArea({ city: 'Ikeja', latitude: 6.6018, longitude: 3.3515 })` returns `geoCell: geoCellOf(6.6, 3.35)` and rounded coordinates.
- [ ] Test: `shopArea({ city: 'Ikeja' })` returns the city and null coordinates; a blank city throws `AREA_REQUIRED`.
- [ ] Test: `cityVariants('Lekki Phase 1, Lagos')` includes `'Lagos'`, `'lagos'`, `'Lekki Phase 1'`.
- [ ] Implement, wire, Flutter picker sends `city`, `latitude`, `longitude` of the chosen place; tests pass; commit.

### Task 5: Hidden search words on each listing

**Files:**
- Create: `amplify/functions/shared/listing-labels.ts`, `amplify/functions/shared/listing-labels.test.ts`
- Modify: `amplify/data/models/storefront.ts` (`Listing.searchWords: a.string()`), `storefront-action/handler.ts` (`upsertListing`), `admin-action/handler.ts` (action `labelListings`)

**Interfaces:**
- Produces: `cleanLabels(raw: unknown, source: string): string` (lower-case words, deduplicated, no digits that are not in `source`, no links or phone numbers, ≤300 characters); `labelListing(sub: string, listing: { title: string; description?: string | null; category: string }, infer?: Infer): Promise<string | null>` (null on any failure); `labelPending(client, limit = 25, infer?): Promise<{ labelled: number }>` (listings with no `searchWords`).
- Prompt asks for `{"type": "...", "names": [...], "misspellings": [...]}`: the product type, other names buyers use including Nigerian and Pidgin ones, likely misspellings. No brands, sizes or numbers the title does not have.

- [ ] Test: `cleanLabels({ type: 'wig', names: ['human hair', 'bone straight', 'iphone 14'], misspellings: ['wigg'] }, 'Bone straight 22 inches')` is `'wig human hair bone straight wigg'` (the "iphone 14" entry dropped for its number).
- [ ] Test `labelListing returns null when AI is unavailable`: an `infer` that throws gives null.
- [ ] Test: `upsertListing` saves with `searchWords: null` when labelling fails and re-labels only when title, description or category changed.
- [ ] Implement, wire, typecheck, tests pass; commit.

### Task 6: Exact, similar and shop-name results

**Files:**
- Create: `amplify/functions/shared/search-understanding.ts`, `amplify/functions/shared/search-understanding.test.ts`
- Modify: `nearby-storefronts.ts`, `nearby-search.ts`, `amplify/tests/` nearby tests

**Interfaces:**
- Produces: `understandSearch(product: string, infer?): Promise<{ names: string[]; keep: string[] } | null>` (other names for the item; `keep` are sizes, colours, brands and model numbers found in the typed text only); `similarMatch(listing: { title: string; description?: string; searchWords?: string | null }, query: string[], names: string[]): number | null` (relevance 0.1–0.4; null when any model number in the query is missing from the title); `shopNameMatch(name: string, query: string[]): boolean` (every query word says a name word, allowing plurals, a one-letter slip, possessive `'s`; at least 2 letters matched); `pruneSimilar(product: string, titles: string[], infer?): Promise<boolean[] | null>`.
- `searchNearbyStorefronts(client, input, extra?: { names?: string[] })` rows gain `match: 'exact' | 'close' | 'similar'`; the result gains `shops: { handle, name, city, logo, distanceKm }[]` for name matches (same verified, LIVE and payout rules, no listing match needed but at least one active listing). Order: exact, close, similar, each nearest first. At most 10 sellers and 3 shops.
- `nearbySearch` calls `understandSearch` when `ai` is true (replacing the over-2-words rule for names only; the existing rewrite stays), then `pruneSimilar` over similar rows when there are any. Either returning null leaves word matching in place.

- [ ] Test: a listing "Bone straight 22 inches" with `searchWords: 'wig human hair'` matches query "wig" as `similar`, below an exact "Wig cap".
- [ ] Test `similar never crosses a model number`: query "iphone 13" against "iPhone 12 Pro" with `searchWords: 'phone iphone'` is null.
- [ ] Test: `shopNameMatch("Zainab's Hair Palace", ['zainab', 'hair'])` is true; `['zara']` is false.
- [ ] Test `search still answers when AI is unavailable`: `understandSearch` and `pruneSimilar` throwing leaves exact and label matches.
- [ ] Test: exact rows sort above similar rows whatever the distance.
- [ ] Implement; tests pass; commit.

### Task 7: Find screen and "Can buyers find you?"

**Files:**
- Create: `amplify/functions/shared/shop-findability.ts` + test, `apps/cleer_user/lib/ui/storefront/widgets/findability_card.dart`
- Modify: `storefront-action/handler.ts` (action `findability`), `nearby_storefronts_screen.dart`, `my_storefront_screen.dart`, `app_en.arb`
- Test: `apps/cleer_user/test/nearby_storefronts_screen_test.dart`, `apps/cleer_user/test/findability_card_test.dart`

**Interfaces:**
- Produces: `shopFindability(store, owner, listings, hasBank): { findable: boolean; issues: ('NO_AREA' | 'PAUSED' | 'NO_PRODUCT' | 'NO_BANK' | 'NOT_VERIFIED' | 'SEARCH_OFF' | 'LOST_DISPUTE')[] }`; `FindabilityCard` shows one row per issue with a fix button (area → Edit shop, paused → Go live, no product → Add listing, bank → payout bank route, ID → verify route, search off → privacy settings) and a green "Buyers near you can find your shop" when none.

- [ ] Test: each condition alone yields exactly its code; a healthy shop yields `findable: true`.
- [ ] Flutter test: results with `match: 'similar'` render under the heading "Similar items near you" after exact rows; a `shops` entry renders as a shop card opening `/s/<handle>`.
- [ ] Implement; tests pass; commit; open PR 2.

## Phase 3: Ava follow-up questions (branch `feat/ava-listing-coach`, on Phase 2)

### Task 8: Listing coach

**Files:**
- Create: `amplify/functions/shared/ava-listing-coach.ts` + test, `apps/cleer_user/lib/ui/ava/widgets/ava_listing_coach_sheet.dart`
- Modify: `rules.ts` (`ava: { listingQuestions: 5 }`), `storefront-action/handler.ts` (action `avaListingTurn`), `my_storefront_screen.dart` (listing editor uses the coach for descriptions), `app_en.arb`
- Test: `apps/cleer_user/test/ava_listing_coach_test.dart`

**Interfaces:**
- Produces: `listingCoachTurn(sub, input: { title: string; description?: string; category: string; answers: { question: string; answer: string | null }[] }, infer?): Promise<{ draft: string; question: { text: string; chips: string[] } | null; done: boolean }>`. `answer: null` means skipped and that topic is not asked again. `question` is null and `done` true once `answers.length >= 5` or nothing important is missing. `keepsToFacts(draft, facts: string): boolean` rejects a draft with a number or capitalised brand absent from title, description and answers; on rejection the previous draft is returned.
- Per-user limit: the existing `claimAvaRequest`. Pool `LISTING`.
- `AvaListingCoachSheet({required String title, String? description, required String category})` pops the final description. Shows the draft, one question, chips, a typed answer box, Skip, and "Use this description" at every step.

- [ ] Test: after 5 answers the turn returns `question: null, done: true` without calling `infer` for a question.
- [ ] Test: a model draft adding "128GB" when no input has it is rejected by `keepsToFacts` and the earlier draft stands.
- [ ] Test: a skipped question's text is passed to the model as "do not ask again".
- [ ] Test `coach still returns the seller's text when AI is unavailable`: `infer` throwing gives `{ draft: description, question: null, done: true }`.
- [ ] Flutter test: tapping a chip sends it as the answer and shows the next question; Skip sends null; "Use this description" pops the current draft.
- [ ] Implement; tests pass; commit; open PR 3.

## Phase 4: Import products (branch `feat/import-products`, on Phase 3)

### Task 9: Drafts from pictures and links

**Files:**
- Create: `amplify/functions/shared/listing-import.ts` + test
- Modify: `rules.ts` (`import: { maxPictures: 10, maxDraftsPerDay: 30 }`), `storefront-action/handler.ts` (actions `importFromPictures`, `importFromLink`, `publishImports`), `storefront-action/resource.ts` (read access to the storage bucket for the seller's own keys, memory and timeout if needed)

**Interfaces:**
- Produces: `type ImportDraft = { title: string; price: number | null; description: string | null; category: 'physical_goods' | 'service_work'; photoKey: string | null; searchWords: string | null }`; `draftFromPicture(sub, image: { key: string; bytes: Uint8Array; mime: string }, infer?): Promise<ImportDraft | null>`; `draftsFromLink(sub, url: string): Promise<ImportDraft[]>` (reuses the reader in `shop-product-lookup.ts`; empty list when the page cannot be read); `cleanDraft(raw): ImportDraft | null` (title 3–80 characters through `cleanUserText`, price a whole number ≥ `RULES.orders.listingMinPrice` or null, null when no product is seen).
- `importFromPictures { keys }`: ≤10 keys, each checked with `assertListingMedia`, daily count claimed per seller (30), returns `{ drafts, failed: number }`. `publishImports { drafts }`: each goes through the same checks as `upsertListing` (price required, new-seller cap) and returns `{ published: number; refused: { index: number; reason: string }[] }`.

- [ ] Test: `cleanDraft({ title: 'Call 08031234567 for wig', price: '45,000' })` gives title `'Call for wig'` and price `45000`; `price: 'DM for price'` gives null.
- [ ] Test `a picture with no product gives no invented listing`: model output `{ product: false }` returns null.
- [ ] Test: 11 keys fail with `TOO_MANY_PICTURES`; the 31st draft of the day fails with `IMPORT_LIMIT`.
- [ ] Test `import reports failure when AI is unavailable`: `infer` throwing counts the picture in `failed` and still returns the others.
- [ ] Test: `publishImports` refuses a draft with no price and one above the new-seller cap, and publishes the rest.
- [ ] Implement; tests pass; commit.

### Task 10: Import page

**Files:**
- Create: `apps/cleer_user/lib/ui/storefront/import/import_products_screen.dart`
- Modify: `my_storefront_screen.dart` (Import button beside Add listing; replaces the "Coming soon: WhatsApp catalogue" card in `storefront_grow_tab.dart`), `routing/routes.dart` (`/profile/storefront/import`), `business/tools/tools_data.dart` (tile `import`), `app_en.arb`
- Test: `apps/cleer_user/test/import_products_test.dart`

- [ ] Test: the first step names WhatsApp, Facebook, Instagram, X and TikTok and offers "Choose screenshots or photos" and "Paste a page link" (with "may not work for every page"); drafts list is editable; a draft without a price shows "Add a price" and Publish stays disabled for it; removing a draft drops it; the result line reads "<n> products added".
- [ ] Implement; `flutter analyze && flutter test`; commit; open PR 4.

## Phase 5: Share with contacts (branch `feat/share-with-contacts`, on Phase 4)

### Task 11: Share page

**Files:**
- Create: `apps/cleer_user/lib/ui/storefront/share/share_contacts_screen.dart`, `apps/cleer_user/lib/ui/storefront/share/phone_numbers.dart`
- Modify: `my_storefront_screen.dart` (button), `storefront_grow_tab.dart` (Share kit), `app_en.arb`
- Test: `apps/cleer_user/test/share_contacts_test.dart`

**Interfaces:**
- Consumes: `pickPhoneContactProvider`, `contactPickerAvailableProvider`, `shareOnWhatsApp`.
- Produces: `parsePhoneNumbers(String pasted): List<String>` (E.164, Nigerian `0…` becomes `+234…`, duplicates removed, 10–15 digits); `waLink(String number, String text): Uri`.

- [ ] Test: `parsePhoneNumbers('0803 123 4567, +234 803 123 4567\n08031234568 abc')` is `['+2348031234567', '+2348031234568']`.
- [ ] Test: when contacts are unavailable the "Pick from contacts" button is absent and the paste box is shown; each chosen person has a "Send on WhatsApp" row that marks itself sent after opening.
- [ ] Implement; tests pass; commit; open PR 5.

## Phase 6: Page notes and layout (branch `feat/seller-page-notes-layout`, on Phase 5)

### Task 12: Page notes

**Files:**
- Create: `apps/cleer_user/lib/ui/common/page_note.dart`, `apps/cleer_user/lib/domain/providers/page_notes_store.dart`
- Modify: seller pages (shop tabs, Edit shop, Import, Share with contacts, Business tools, each real tool screen), `app_en.arb`
- Test: `apps/cleer_user/test/page_note_test.dart`

**Interfaces:**
- Produces: `PageNote({required String id, required String text, IconData? icon})` (soft blue tint card, one sentence, close button); `PageNoteHelpButton({required String id})` (a "?" for the app bar that shows the note again); `pageNotesProvider` stores dismissed ids under secure-storage key `page_notes_hidden`.

- [ ] Test: the note shows on first build; tapping close hides it and stores the id; the "?" shows it again; a storage read failure shows the note.
- [ ] Implement; add one note per page with plain one-sentence copy; tests pass; commit.

### Task 13: Business tools groups and setup checklist

**Files:**
- Modify: `business/tools/tools_data.dart` (each tool gets `group`), `business/widgets/business_tools_screen.dart`, `my_storefront_screen.dart`
- Create: `apps/cleer_user/lib/ui/storefront/widgets/setup_checklist.dart`
- Test: `apps/cleer_user/test/business_tools_test.dart`, `apps/cleer_user/test/setup_checklist_test.dart`

**Interfaces:**
- Groups and order: **Sell** (store, import, voice, pre, booking, stock, promote), **Get paid** (today, paid, split, plans, quote, supplier), **Customers** (customers, bring, warn), **Delivery** (delivery, track, deliver, job), **Records** (books, statement, staff). Each heading has a one-line caption. Tiles keep their destinations. A tool not in the current mode stays hidden.
- `SetupChecklist({required Storefront store, required int listingCount, required bool shared})`: rows Picture, Area, First product, Share with contacts; each opens its page; the card is gone when all four are done. "Shared" is remembered under secure-storage key `shop_shared_once`.

- [ ] Test: Products mode renders the five headings in order with their tiles under them; no tile from the old grid is missing.
- [ ] Test: a shop with a logo, an area, one listing and `shared: true` renders no checklist; missing a logo shows "Add a shop picture" first.
- [ ] Implement; `flutter analyze && flutter test`; commit; open PR 6.

## Finish

- [ ] Each phase: render and tap through the changed pages in a browser build against testing before calling it done.
- [ ] Deploy to testing only on the owner's word, backend first, by the testing deploy procedure; run the one-time `labelListings` pass after the backend deploy.
