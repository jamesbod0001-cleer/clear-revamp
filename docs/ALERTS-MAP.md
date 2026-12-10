# Alerts-Map · every alert, what it opens, and where the code stands

The board (Alerts-Map) lists the alerts Cleer sends and the screen each one opens. Rule from the board: every alert opens the screen where you can act on it, and says what happened, the amount and what to do next (those wording rules live in `amplify/functions/shared/notification-copy.ts`).

Status as of 10 Dec 2026, worked out by reading the server's alert headings against the board:
- **Same**: sent today with the board's meaning.
- **Words differ**: sent today, the wording is the app's, not the board's.
- **In-app only**: a banner or page in the app, not a pushed alert.
- **Missing**: nothing sends it yet.

Built: **We locked your account to keep it safe**, **New sign-in on another phone** (both by push and by text to the account's own number), **A card payment was reversed** (the seller is told not to send the item; before, it only said "Payout on hold"), and **Adaeze sent a packing photo** (abroad orders).

| Group | Board alert | What it opens | Status | Today's alert or screen |
| --- | --- | --- | --- | --- |
| Payments | Your payment didn't go through · Nothing left your account | The pay step | In-app only | Payment problem screens (`payment_problems/`) |
| Payments | Your USSD payment timed out | The pay step | In-app only | Payment problem screens |
| Payments | Payment came from a different name | Payment problem page | In-app only | Payment problem screens |
| Payments | Your transfer was ₦9,000 short | Pay the rest or refund | In-app only | Underpaid page (`underpaidTopUpMs`) |
| Payments | You sent more than the price | Overpaid page | In-app only | Overpaid refund |
| Payments | This deal goes over your limit | Raise your limit | In-app only | Edge-Limit-Mid |
| Delivery | Your rider is 5 minutes away | Delivery page | Same | Back-4 notice (`riderNearMinutes`) |
| Delivery | Your parcel is at the bus park | Delivery page | Same | "Your parcel is at the bus park" |
| Delivery | Your parcel has left Nigeria | Abroad tracking | Missing | Needs a carrier feed (see below) |
| Delivery | Adaeze sent a packing photo | Packing proof | Same | `shared/abroad-alerts.ts`: sent when the seller adds overseas tracking with a packing photo (one alert, not two) |
| Delivery | Your parcel is held at customs | Abroad-7-Customs | Missing | Needs a carrier feed (see below) |
| Delivery | Your parcel has arrived · check it, then release | Deal page | Same | "Your parcel has arrived · check it, then release the money" |
| Delivery | Delivery failed. It is going back | Delivery page | Same | "Delivery failed. It went back to the seller" (courier). A rider's failed drop keeps "The rider couldn’t deliver", because the buyer can still call within the hour |
| Delivery | The courier can't find your parcel · money stays held | Edge-Del-Lost | Same | "The courier couldn't find your parcel" |
| Delivery | You reported a problem late | Edge-Del-Late | In-app only | Late report banner |
| Cancelling | Your cancellation is being checked | Cancel status | Same | "Your cancellation is being checked" · nothing is released meanwhile |
| Cancelling | Send the item back to get your refund | Return booking | Same | Buyer: "Send the item back to get your refund"; the seller still gets "Pay for the return courier" |
| Cancelling | Your dispute was decided | Decided dispute | Same | "Dispute decided" |
| Cancelling | Your trust score went down | Trust score | Same | Trust change alert (`trust:score`) |
| Scam Shield | Someone claiming to be Cleer staff messaged you | Scam Shield | In-app only | Chat warning (scan-chat-message) |
| Scam Shield | A link in your chat looks unsafe | Scam Shield | In-app only | Chat link guard |
| Scam Shield | You were asked to pay outside Cleer | Scam Shield | In-app only | Chat warning |
| Scam Shield | That payment alert wasn't from Cleer | Fake alert page | In-app only | Scam-Fake-Alert |
| Selling | Tunde wants to cancel · agree or decline | Cancel answer | Words differ | Cancel request alert |
| Selling | The buyer hasn't confirmed yet | Deal page | In-app only | SilentBuyerCard |
| Selling | Your payout didn't reach your bank | Payout account | Same | "Your payout didn’t reach your bank" (the body says why: a failed transfer or a name that doesn't match) |
| Selling | A card payment was reversed · don't send the item | Deal page | Same | `shared/chargeback.ts` `reversalAlertText`; the buyer gets "Your bank reversed this payment" |
| Selling | Chidi paid with your pay code · send the item | Deal page | Words differ | Paid alert for link deals |
| Selling | Someone copied your listing · we paused their code | Pay codes | Same | "Someone copied your advert" |
| Selling | New order from the UK · send a packing photo first | Deal page | Words differ | New paid order alert |
| Selling | Amaka paid her deposit · you can start | Dep-4 order | Words differ | Paid alert |
| Selling | Kemi didn't come · what happens to her deposit | Dep-7 page | Same | "Your customer hasn't come" (Dep-7, PR #41) |
| Selling | 3 buyers near you want what you sell | Wanted near you | Same | Wanted-near-you alert |
| Account | New sign-in on another phone · was this you? | Devices | Same | `signInAlert` in `shared/takeover-lock.ts`: push and text, once per phone, under the lock's switch |
| Account | We locked your account to keep it safe | Lock pages | Same | **Built here** |
| Account | Your ID check needs a person | ID status | In-app only | ID check pages |
| Account | We couldn't verify your ID · try the selfie again | ID check | Same | "We couldn’t verify your ID" (older alerts with the old heading still open the ID page) |
| Account | That NIN is linked to another account | ID check | In-app only | ID refusal page |
| Account | You already have a Cleer account · log in | Log in | In-app only | Sign-up page |
| Account | You must be 18 to use Cleer | Date of birth | In-app only | Sign-up page |
| Account | This phone has another Cleer account | Device page | In-app only | Sign-in page |
| Nothing to show | You're offline | Offline page | In-app only | Offline banner |
| Nothing to show | We couldn't load your deals | Retry | In-app only | Load failed views |
| Nothing to show | No deals yet | Deals | In-app only | Empty Deals |

## Still to build

**Your parcel has left Nigeria** and **Your parcel is held at customs** need data Cleer doesn't get yet. A parcel sent abroad is tracked with the seller's own DHL, UPS or FedEx number, which only links to the carrier's page. Cleer receives no scans from those carriers, and no courier feed we use reports customs. Sending these alerts needs a tracking feed from the international carriers (or a tracking aggregator). Until then, guessing from the time since shipping would tell people things that may not be true, so nothing is sent.

Renamed to the board's words on 10 Dec 2026: the bus park, the parcel has arrived, delivery failed, the cancellation being checked, sending the item back, the payout, and the ID check. The rows still marked "Words differ" (cancel requests, link and deposit payments, new orders) carry the person's name and the amount, which the board's examples also do. They are worded per deal, so they stay as they are.
