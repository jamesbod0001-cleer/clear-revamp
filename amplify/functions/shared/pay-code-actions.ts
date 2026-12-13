import { randomInt } from 'node:crypto';
import { fail } from './auth.utils';
import { listAll } from './list-all';
import { createActivityRecord } from './activity.utils';
import { sellerPayoutDestination } from './seller-checkout';
import { payoutNameVerdict, destinationName } from './payout-name';
import { assertListingMedia } from './upload-ownership';
import { publicFirstName } from './public-name';
import { linkSales, waitingOrders } from './link-sales';
import {
  copiedFrom, newProofCode, payCodeFor, payCodeGuard, proofCodeFresh, stateAfterTurnOn, validPayCode, validPhotoMark,
  type PayCodeGuard, type PayCodeState,
} from './pay-code-guard';

/**
 * The seller's side of pay codes, called from growth-action:
 *  payCodeStatus · turnOnPayCode · payCodeChallenge · submitPayCodeProof · setPayCodePhotos · watchPayCode
 */
export const PAY_CODE_ACTIONS = ['payCodeStatus', 'turnOnPayCode', 'payCodeChallenge', 'submitPayCodeProof', 'setPayCodePhotos', 'watchPayCode'] as const;

/** Why a person checks a code, shown in the staff queue. */
export function guardReasons(g: PayCodeGuard, extra: string[] = []): string[] {
  return [...new Set([
    ...(g.band === 'NEW' ? ['NEW_SELLER'] : []),
    ...(g.needsPhoto && g.band !== 'NEW' ? ['OVER_PHOTO_PRICE'] : []),
    ...(g.secondCheck ? ['HIGH_RISK_ITEM'] : []),
    ...(g.band === 'BUILDING' ? ['BUILDING_SCORE'] : []),
    ...extra,
  ])];
}

/** A pay code no other link uses: letters from the title and two digits, three after a few clashes. */
export async function uniquePayCode(client: any, title: string): Promise<string> {
  for (let i = 0; i < 12; i++) {
    const code = payCodeFor(title, randomInt(0, i < 6 ? 100 : 1000), i < 6 ? 2 : 3);
    if (!validPayCode(code)) continue;
    const { data } = await client.models.PaymentLink.paymentLinkByPayCode({ payCode: code });
    if (!data?.length) return code;
  }
  fail('PAY_CODE_UNAVAILABLE', 'We could not make a pay code. Try again.');
}

export async function sellerGuard(client: any, me: any, sub: string, link: any) {
  const dest = await sellerPayoutDestination(client, sub);
  const verdict = dest ? payoutNameVerdict(me, destinationName(dest), dest.nameAcceptedName) : null;
  const guard = payCodeGuard({
    trust: me.trustScore ?? null, completed: me.completedCount ?? 0,
    idVerified: me.kycTier === 'NIN' || me.kycTier === 'BUSINESS',
    hasPayoutAccount: !!dest, payoutInOwnName: verdict?.ok === true,
    amount: link.amount ?? null, title: link.title,
  });
  return { guard, payoutName: verdict?.expected ?? null, bankName: dest?.bankName ?? null };
}

/**
 * Which links the guard checks: fixed-price goods, the kind copied adverts sell. Services, open amounts (the seller
 * confirms each amount) and monthly retainers keep the earlier rule and open straight away, with a pay code too.
 */
export const guardedLink = (link: any) => link.monthlyRetainer !== true && link.amount != null && (link.category ?? 'physical_goods') === 'physical_goods';

/** Sets up a new link's pay code and opens it straight away when nothing needs checking. */
export async function startPayCode(client: any, me: any, sub: string, link: any, now: string) {
  const payCode = link.payCode ?? await uniquePayCode(client, link.title);
  if (!guardedLink(link)) {
    const { data } = await client.models.PaymentLink.update({ id: link.id, payCode });
    return data ?? { ...link, payCode };
  }
  const { guard } = await sellerGuard(client, me, sub, link);
  const state = stateAfterTurnOn(guard, false);
  const { data } = await client.models.PaymentLink.update({
    id: link.id, payCode, guardState: state, guardReasons: guardReasons(guard), ...(state === 'REVIEW' ? { submittedAt: now } : {}),
  });
  return data ?? { ...link, payCode, guardState: state };
}

const ownLink = async (client: any, sub: string, id: unknown) => {
  const { data: l } = await client.models.PaymentLink.get({ id: String(id ?? '') });
  if (!l || l.ownerId !== sub) fail('NOT_FOUND', 'This link is not in your account.');
  return l;
};

const view = (l: any) => ({
  id: l.id, title: l.title, amount: l.amount, payCode: l.payCode ?? null, guardState: l.guardState ?? null,
  guardReasons: l.guardReasons ?? [], proofPhoto: l.proofPhoto ?? null, proofAt: l.proofAt ?? null, photos: l.photos ?? [],
  copyAlerts: typeof l.copyAlerts === 'string' ? JSON.parse(l.copyAlerts) : l.copyAlerts ?? [], reviewNote: l.reviewNote ?? null,
});

export async function payCodeAction(client: any, me: any, sub: string, action: string, p: any, now: string): Promise<unknown> {
  switch (action) {
    case 'payCodeStatus': {
      let l = await ownLink(client, sub, p.linkId);
      if (!l.payCode) l = { ...l, ...(await client.models.PaymentLink.update({ id: l.id, payCode: await uniquePayCode(client, l.title) })).data };
      const { guard, payoutName, bankName } = await sellerGuard(client, me, sub, l);
      const deals = await listAll<any>(nextToken => client.models.Agreement.agreementsBySellerAndDate({ recipientId: sub }, { nextToken, limit: 200 }));
      // PayBtn-8: new orders waiting to be sent, with the buyer's first name only (never their surname or number).
      const waiting = await Promise.all(waitingOrders(l.id, deals).map(async ({ buyerId, ...o }) => {
        const buyer = buyerId ? (await client.models.User.get({ id: buyerId }).catch(() => ({ data: null }))).data : null;
        return { ...o, buyerFirstName: publicFirstName(buyer) };
      }));
      return { link: view(l), guard, payoutName, bankName, sales: { ...linkSales(l.id, deals, now), waiting } };
    }
    case 'turnOnPayCode': {
      const l = await ownLink(client, sub, p.linkId);
      if (!guardedLink(l)) return { link: view(l), guard: (await sellerGuard(client, me, sub, l)).guard };
      if (l.guardState === 'REJECTED' || l.guardState === 'PAUSED') fail('PAY_CODE_UNDER_REVIEW', 'Cleer is checking this code. We’ll tell you when it’s done.');
      const { guard } = await sellerGuard(client, me, sub, l);
      const state: PayCodeState = stateAfterTurnOn(guard, !!l.proofPhoto && l.guardState !== 'PROOF');
      const { data } = await client.models.PaymentLink.update({
        id: l.id, payCode: l.payCode ?? await uniquePayCode(client, l.title), guardState: state, guardReasons: guardReasons(guard),
        ...(state === 'REVIEW' ? { submittedAt: now } : {}),
      });
      return { link: view(data ?? l), guard };
    }
    case 'payCodeChallenge': {
      const l = await ownLink(client, sub, p.linkId);
      const code = newProofCode(n => randomInt(0, n));
      await client.models.PaymentLink.update({ id: l.id, proofCode: code, proofCodeAt: now });
      return { code, issuedAt: now };
    }
    case 'submitPayCodeProof': {
      const l = await ownLink(client, sub, p.linkId);
      if (!l.proofCode || !proofCodeFresh(l.proofCodeAt, Date.parse(now))) fail('PROOF_CODE_EXPIRED', 'That code has expired. Take the photo again with the new code.');
      if (typeof p.photo !== 'string' || !p.photo.includes('/paycode/')) fail('INVALID_MEDIA_KEY', 'Take the photo in Cleer.');
      await assertListingMedia(client, sub, [p.photo]);
      const { guard } = await sellerGuard(client, me, sub, l);
      const state: PayCodeState = guard.blockers.length ? 'SETUP' : 'REVIEW';
      const { data } = await client.models.PaymentLink.update({
        id: l.id, proofPhoto: p.photo, proofAt: now, proofCodeShown: l.proofCode, proofCode: null, guardState: state,
        guardReasons: guardReasons(guard, ['LIVE_PHOTO']), submittedAt: now,
      });
      return { link: view(data ?? l), guard };
    }
    case 'setPayCodePhotos': {
      const l = await ownLink(client, sub, p.linkId);
      const photos: { key: string; mark: string }[] = Array.isArray(p.photos) ? p.photos.slice(0, 6) : [];
      if (!photos.length || photos.some(x => !validPhotoMark(x?.mark))) fail('INVALID_PHOTOS', 'Add one to six photos.');
      await assertListingMedia(client, sub, photos.map(x => x.key));
      const found: { ownerId: string; linkId: string; mark: string }[] = [];
      for (const x of photos) {
        const { data } = await client.models.PhotoMark.get({ id: x.mark });
        if (data) found.push({ ownerId: data.ownerId, linkId: data.linkId, mark: x.mark });
      }
      const originals = copiedFrom(sub, found);
      if (originals.length) {
        // Someone else's photos: this code is paused before anyone pays, and the seller who owns them is told.
        await client.models.PaymentLink.update({ id: l.id, photos: photos.map(x => x.key), guardState: 'PAUSED', copiedFromLinkId: originals[0], guardReasons: ['COPIED_PHOTOS'], submittedAt: now });
        for (const original of originals) {
          const { data: o } = await client.models.PaymentLink.get({ id: original });
          if (!o) continue;
          const alerts = typeof o.copyAlerts === 'string' ? JSON.parse(o.copyAlerts) : (o.copyAlerts ?? []);
          const count = found.filter(f => f.linkId === original).length;
          await client.models.PaymentLink.update({ id: o.id, copyAlerts: JSON.stringify([{ linkId: l.id, photos: count, at: now }, ...alerts].slice(0, 20)) });
          await createActivityRecord(client, o.ownerId, 'PAYMENT', 'Someone copied your advert',
            `We found ${count} of your photos on another seller’s pay code and paused it before anyone paid.`, o.id).catch(() => undefined);
        }
        return { copied: true, link: view({ ...l, guardState: 'PAUSED' }) };
      }
      for (const x of photos) {
        await client.models.PhotoMark.create({ id: x.mark, ownerId: sub, linkId: l.id, createdAt: now }).catch(() => undefined);
      }
      const { data } = await client.models.PaymentLink.update({ id: l.id, photos: photos.map(x => x.key), photoMarks: photos.map(x => x.mark) });
      return { copied: false, link: view(data ?? l) };
    }
    case 'watchPayCode': {
      const { data: l } = await client.models.PaymentLink.get({ id: String(p.linkId ?? '') });
      if (!l) fail('NOT_FOUND');
      const watchers: string[] = l.watchers ?? [];
      if (!watchers.includes(sub) && watchers.length < 200) await client.models.PaymentLink.update({ id: l.id, watchers: [...watchers, sub] });
      return { watching: true };
    }
  }
  fail('UNKNOWN_ACTION');
}
