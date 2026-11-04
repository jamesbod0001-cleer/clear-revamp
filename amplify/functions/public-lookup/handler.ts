import { paymentCapabilities } from '../shared/payment-capabilities';
import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { env } from '$amplify/env/public-lookup';
import type { Schema } from '../../data/resource';

const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();

const LOOKALIKE = /(c1eer|cieer|clleer|cleer-ng|cleerng|cleer\.(com|co|net|org|app)|cleerpay|kleer)/i;
const fail = (code: string, msg: string): never => { const e = new Error(`${code}|${msg}`); e.name = code; throw e; };

/**
 * publicLookup(kind, params) — API-key query for signed-out pages. Returns only non-sensitive fields.
 *  paymentLink {handle, slug} → link + seller preview (first name + last initial, verified, trust, completed)
 *  verifyLink  {url}          → GENUINE | EXPIRED | REVOKED | NOT_FOUND | NOT_CLEER | LOOKALIKE
 * Protect with the WAF rate rule (see HANDOFF v3).
 */
export const handler = async (event: any): Promise<string | undefined> => {
  const p = typeof event.arguments.params === 'string' ? JSON.parse(event.arguments.params) : (event.arguments.params ?? {});
  switch (event.arguments.kind) {
    case 'appConfig':
      return JSON.stringify({ minAppBuild: Number(process.env.MIN_APP_BUILD ?? 0), paymentEnvironment: process.env.AMPLIFY_DATA_BUSINESS_ENV === 'prod' ? 'live' : 'sandbox', ...paymentCapabilities(), paymentsReady: process.env.AMPLIFY_DATA_BUSINESS_ENV !== 'prod' || process.env.FLW_PAYMENTS_READY === 'true' });
    case 'paymentLink': {
      const { data } = await client.models.PaymentLink.paymentLinkBySlug({ handle: String(p.handle ?? '').toLowerCase(), slug: { eq: String(p.slug ?? '') } });
      const l = data[0];
      if (!l) return JSON.stringify(null);
      await client.models.PaymentLink.update({ id: l.id, views: (l.views ?? 0) + 1 });
      const { data: u } = await client.models.User.get({ id: l.ownerId });
      return JSON.stringify({
        id: l.id, title: l.title, slug: l.slug, handle: l.handle, amount: l.amount, active: l.active, views: l.views, paidCount: l.paidCount,
        seller: u ? { name: `${u.legalFirstName ?? u.firstName} ${(u.legalLastName ?? u.lastName ?? '').slice(0, 1)}.`, verified: u.kycTier === 'NIN' || u.kycTier === 'BUSINESS', business: u.kycTier === 'BUSINESS' ? u.businessName : null, trust: u.trustScore ?? null, completed: u.completedCount ?? 0 } : null,
      });
    }
    case 'verifyLink': {
      const url = String(p.url ?? '').trim();
      const host = new URL(process.env.PUBLIC_WEB_BASE!).host.replace(/\./g, '\\.');
      if (LOOKALIKE.test(url) && !new RegExp(`^(https?://)?(www\\.)?${host}/`, 'i').test(url)) return JSON.stringify({ status: 'LOOKALIKE' });
      const m = new RegExp(`^(?:https?://)?(?:www\\.)?${host}/(a|p|s)/([^?#]+)`, 'i').exec(url);
      if (!m) return JSON.stringify({ status: 'NOT_CLEER' });
      const [, kind, rest] = m;
      if (kind === 'a') {
        const { data } = await client.models.Agreement.listAgreementByShortCode({ shortCode: rest.toUpperCase() });
        const ag = data[0];
        if (!ag) return JSON.stringify({ status: 'NOT_FOUND' });
        const { data: c } = await client.models.User.get({ id: ag.initiatorId });
        const status = ag.linkRevokedAt ? 'REVOKED' : (ag.linkExpiresAt && ag.linkExpiresAt < new Date().toISOString()) ? 'EXPIRED' : 'GENUINE';
        return JSON.stringify({ status, creatorFirstName: c?.firstName, createdAt: ag.createdAt, lockedToMasked: ag.invitedPhone ? `${ag.invitedPhone.slice(0, 7)}•••${ag.invitedPhone.slice(-2)}` : null });
      }
      if (kind === 'p') {
        const [handle, slug] = rest.split('/');
        const { data } = await client.models.PaymentLink.paymentLinkBySlug({ handle: handle.toLowerCase(), slug: { eq: slug ?? '' } });
        return JSON.stringify({ status: !data[0] ? 'NOT_FOUND' : data[0].active ? 'GENUINE' : 'REVOKED', createdAt: data[0]?.createdAt });
      }
      const { data } = await client.models.Storefront.storefrontByHandle({ handle: rest.split('/')[0].toLowerCase() });
      return JSON.stringify({ status: !data[0] ? 'NOT_FOUND' : data[0].status === 'LIVE' ? 'GENUINE' : 'REVOKED', creatorFirstName: data[0]?.name });
    }
    default: fail('UNKNOWN_KIND', 'Unknown lookup');
  }
};
