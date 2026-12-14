# Storefront seller support: design

Date: 14 December 2026. Approved by the owner in conversation the same day.

## Why

A seller should be able to open a shop, make it look like theirs, fill it
quickly from what they already post on social apps, be found by nearby
buyers, and tell their own contacts, without needing help. Today the shop
shows initials only, the name cannot be edited, nothing can be imported, the
shop is easily hidden from Find a product, and Business tools is a flat grid
of 18 tiles.

## Goals

1. Shop picture or logo.
2. One page to edit shop details.
3. A shop shows when a nearby buyer searches its product, something similar,
   or the shop's name.
4. Import products from WhatsApp, Facebook, Instagram, Twitter/X and TikTok.
5. Share the shop with phone contacts.
6. Ava rewrites a description, then asks follow-up questions until the draft
   is complete.
7. A small, pretty note on each page saying what the page is for.
8. Business tools and the storefront arranged so they are easy to understand.

## Non-goals

- No official Meta, X or TikTok account connection (needs outside approval).
- No change to the shop link name (handle): it stays fixed.
- No change to payment, payout, delivery or dispute rules.
- No production deploy. Testing only.

## Anti-goals

- Ava or import inventing a detail the seller did not give or the picture
  does not show.
- A listing going live without the seller tapping publish.
- Search that stops working when the AI budget for the day is used up.
- "Similar" results pushing exact matches down.
- A flow that only works on a phone: every flow must finish in a browser.

## Constraints

- Every cost lands on buyer, seller or courier; Cleer absorbs none. AI spend
  stays inside the existing daily budget and its shares
  (`ai-cost-controls.ts`, `AI_POOL_SHARES`).
- Blue theme, no navy backgrounds, plain words, shared kit widgets.
- New schema fields are kept few (adding fields has broken the type check
  before, TS2590). Prefer fields on `Storefront` and `StorefrontListing`.
- New strings go in `app_en.arb`; other languages fall back.
- Dismissed notes are remembered with `FlutterSecureStorage` (the app has no
  shared_preferences).

## Approaches

Import:
- **Screenshots or photos (picked).** Works for every social app, needs no
  approval, no passwords, ships now. Costs AI budget per picture.
- Paste a page link: kept as a best-effort extra, labelled "may not work for
  every page", reusing the existing public page reader
  (`shop-product-lookup.ts`).
- Official Meta connection: rejected, weeks of approval and covers only two
  of the five apps.

Similar-product search:
- **AI labels at save time plus AI understanding per search (picked).**
  Search matches hidden labels with no AI call; one AI call per search adds
  other names; one AI pass prunes the similar list. Falls back to word
  matching when the budget is spent.
- Fixed synonym list only: rejected, misses Nigerian and Pidgin names.
- Embedding index: rejected for now, new infrastructure for a small catalogue.

## Design

### 1. Shop picture
- Tap the round picture on your shop to add or change it (camera or gallery;
  browser file picker on web). Stored under `storefronts/{identityId}/logo/`.
- Backend `update` checks the logo key belongs to the seller.
- Shown on the owner's shop, the public shop, Find a product results, the
  seller card and Promote. Initials stay as the fallback.

### 2. Edit shop
- One "Edit shop" page: picture, name, bio, city and area, hours, WhatsApp,
  Instagram, delivery, returns, pickup address.
- Name: 3 to 40 characters, cleaned of links and phone numbers. Can change
  once every 30 days (`RULES.storefront.nameChangeDays = 30`); the page says
  when the next change is allowed.

### 3. Find a product
- Opening a shop asks for the area from the existing places list and saves
  the location, so the shop is findable from day one.
- City matching ignores case, extra spaces and trailing ", Lagos" style parts;
  a shop whose area sits inside the buyer's city matches.
- Each listing gets hidden search labels when saved or imported: product
  type, other names (including Nigerian and Pidgin), likely misspellings.
  AI, listing share of the budget. If the budget is spent, the listing saves
  without labels and is labelled later by a sweep.
- One-time labelling pass for existing listings (admin action, testing).
- Per search, signed-in buyers: AI returns what the item is, other names and
  must-keep details (size, colour, brand, model number). Numbers stay strict.
- Results: exact matches nearest first; then "Similar items near you",
  nearest first, pruned by one AI pass (signed-in only, skipped when the
  budget is spent); then a shop matched by name, shown as the shop.
- Shop name match needs no AI: small misspellings and missing words allowed.
- Signed-out buyers get label matching and shop-name matching, no live AI.
- "Can buyers find you?" card on the owner's shop lists anything hiding the
  shop (no area, paused, no active product in stock, no payout bank, ID not
  verified, search switched off in privacy) with a button to fix each.

### 4. Import products
- "Import products" button on the shop, showing WhatsApp, Facebook,
  Instagram, X and TikTok.
- Pick up to 10 screenshots or photos. Ava drafts one listing per picture
  (title, price if shown, description, labels). The picture becomes the
  listing photo.
- Or paste a public page link (best effort).
- Review screen: edit or remove each draft, then "Publish". Nothing is live
  before that. Drafts without a price cannot be published until one is typed.
- Limits: 10 pictures per import, 30 imported drafts a day per seller, the
  ₦50,000 new-seller cap still applies.

### 5. Share with contacts
- "Share with contacts" on the shop: pick people, then WhatsApp opens for
  each with the shop link and a short message.
- Where the browser cannot open contacts (iPhone Safari, desktop), the seller
  types or pastes numbers instead.

### 6. Ava
- After the first rewrite Ava asks about what is missing, one short question
  at a time, with tap-to-answer chips, a typed answer and "Skip".
- Products: size, colour, condition, what is in the box, and the like.
  Services: what is included, how long it takes.
- The draft updates after each answer. She stops when nothing important is
  missing, or after 5 questions.
- She never states a detail the seller did not give.

### 7. Page notes
- One small note at the top of each seller page (shop, each shop tab, Edit
  shop, Import, Business tools, each tool) with one sentence on what the page
  is for. Dismissible; a "?" in the bar brings it back.

### 8. Layout
- Business tools: tiles grouped under Sell, Get paid, Customers, Delivery,
  Records, each with a one-line caption. Same tiles, same destinations.
- Storefront: a "Finish setting up" checklist at the top (picture, area,
  first product, share) that disappears when done; Import and Share with
  contacts sit beside Add listing.

## Delivery

Separate pull requests to the owner's repo, stacked in this order, testing
only, the owner merges:

1. Shop picture and Edit shop.
2. Find a product (area at open, matching, labels, similar, findability card).
3. Ava follow-up questions.
4. Import products.
5. Share with contacts.
6. Page notes and layout.

Each is tap-tested in a browser before it is called done.

## Left to the builder

- Exact wording of notes and questions, in plain words.
- Prompt wording for labels, search understanding, pruning and import.
- Field names, as long as new schema fields stay few.
