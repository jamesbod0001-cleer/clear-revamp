import { a } from "@aws-amplify/backend";

/**
 * A card a buyer chose to keep for next time (shared/saved-cards.ts). What the app may show only: the brand, last four
 * digits and expiry. Written only by the server, after Flutterwave verified a card payment the buyer asked to save.
 *
 * The Flutterwave card token is NOT on this row. It lives in the SavedCardVault table (backend.ts), which only the
 * payment functions can read: no app user, staff member included, can read a token. Cleer never sees the card number.
 * The id is fixed by owner + brand + last four + expiry, so the same card saved twice is one row.
 */
export const SavedCard = a.model({
  id: a.id().required(),
  ownerId: a.id().required(),
  brand: a.string().required(),      // VISA, MASTERCARD, VERVE… as Flutterwave reports it
  last4: a.string().required(),
  expiryMonth: a.integer().required(),
  expiryYear: a.integer().required(), // four digits
  issuerCountry: a.string(),
  createdAt: a.datetime(),
}).identifier(['id'])
  .secondaryIndexes(index => [index('ownerId').queryField('savedCardsByOwner')])
  .authorization(allow => [allow.ownerDefinedIn('ownerId').identityClaim('sub').to(['read'])])
  .disableOperations(['subscriptions']);
