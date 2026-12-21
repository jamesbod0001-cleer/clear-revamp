import { randomBytes } from 'node:crypto';
import { sha256 } from './proof-chain';
import { fail } from './auth.utils';
import { riderLinkAction, riderMessage } from './rider-web';
import { MAX_CODE_ATTEMPTS } from './handover-code';
import { RIDER_LINK_DAYS } from './rider-link';
import { riderLang } from './rider-texts';

/**
 * What the WhatsApp assistant asks the rider gateway, by direct invoke only (never from the public URL). The rider is
 * the WhatsApp number itself: it must be the phone the seller assigned to the job.
 */
export type RiderChatRequest =
  | { op: 'jobs'; phone: string }
  | { op: 'act'; phone: string; shipmentId: string; action: string; code?: string; reason?: string; note?: string }
  | { op: 'lang'; phone: string; lang: string }
  | { op: 'bankLink'; phone: string; shipmentId: string };

/** One job as the chat shows it. Same facts as the rider page: the buyer's street only once the parcel is on its way. */
export type RiderJob = {
  id: string; ref: string; status: string; step: number; accepted: boolean; arrived: boolean; declined: boolean; done: boolean;
  canAct: boolean; atDoor: boolean; item: string | null; dropArea: string | null; dropKm?: number | null; lang: string; deliveredAt: string | null;
  pickup: { name: string | null; phone: string | null; address: string | null; lat?: number; lng?: number } | null;
  buyer: { name: string | null; phone: string | null; address: string | null; lat?: number; lng?: number } | null;
  fee: { amount: number; status: string; accepted: boolean; bankDue: boolean; bankLast4: string | null; bankName?: string | null; paidAt: string | null } | null;
  /** The buyer changed the address before the first try (rider-new-address.ts addressChange). */
  move?: { state: 'MOVED' | 'PENDING'; area: string | null; km: number | null; extra: number | null } | null;
};

const phoneOk = (p: unknown) => typeof p === 'string' && /^\+[1-9]\d{9,14}$/.test(p);
const PAID = ['RELEASED', 'COMPLETED'];

export async function riderChatOp(client: any, req: RiderChatRequest, apply: (s: any, op: string, arg: string, source: string) => Promise<string>, codeKey: string): Promise<any> {
  if (!req || !phoneOk(req.phone)) fail('INVALID_REQUEST');
  const mine = async () => ((await client.models.Shipment.shipmentsByRiderPhone({ riderPhone: req.phone })).data ?? []).filter((s: any) => s.method === 'RIDER' && s.riderPhone === req.phone);
  const one = async (id: string) => {
    const { data: s } = await client.models.Shipment.get({ id });
    if (!s || s.method !== 'RIDER' || s.riderPhone !== req.phone) fail('NOT_ACTIVE');
    return s;
  };
  switch (req.op) {
    case 'jobs': {
      const all = (await mine()).sort((a: any, b: any) => String(b.createdAt ?? '').localeCompare(String(a.createdAt ?? ''))).slice(0, 20);
      const jobs: RiderJob[] = [];
      for (const s of all) {
        const view = await riderLinkAction(client, { phone: req.phone, shipmentId: s.id }, { action: 'get' }, apply, undefined, codeKey, 'RIDER_WHATSAPP').catch(() => null);
        if (!view) continue;
        const fee = view.payment ? (await client.models.Agreement.get({ id: s.riderFeeAgreementId })).data : null;
        jobs.push({ id: s.id, ref: view.ref ?? '', status: view.status, step: view.step, accepted: view.accepted, arrived: view.arrived, declined: !!view.declined,
          done: view.done, canAct: view.canAct, atDoor: view.atDoor, item: view.item, dropArea: view.dropArea, dropKm: view.dropKm ?? null, lang: riderLang(s.riderLang), deliveredAt: s.deliveredAt ?? null,
          pickup: view.pickup, buyer: view.buyer, move: view.move ?? null,
          fee: view.payment ? { amount: Number(view.payment.amount) || 0, status: view.payment.status, accepted: view.payment.accepted, bankDue: view.payment.bankDue,
            bankLast4: view.payment.bankLast4, bankName: view.payment.bankName ?? null, paidAt: fee && PAID.includes(fee.status) ? fee.releasedAt ?? fee.updatedAt ?? null : null } : null });
      }
      return { jobs };
    }
    case 'act': {
      const s = await one(req.shipmentId);
      const input = { action: req.action, code: req.code, reason: req.reason, note: req.note };
      try {
        const r = await riderLinkAction(client, { phone: req.phone, shipmentId: s.id }, input, apply, undefined, codeKey, 'RIDER_WHATSAPP');
        // A wrong buyer's code: say how many tries are left before the code locks for 30 minutes.
        if (req.action === 'delivered' && /doesn’t match/.test(String(r.message))) {
          const { data: row } = await client.models.HandoverCode.get({ id: s.id });
          return { ...r, ok: false, wrongCode: true, triesLeft: Math.max(0, MAX_CODE_ATTEMPTS - (row?.attempts ?? 0)) };
        }
        // A wrong seller's code, at pickup or when bringing the parcel back, changes nothing: the chat must not say it worked.
        if ((req.action === 'pickup' || req.action === 'returned') && /doesn’t match/.test(String(r.message))) return { ...r, ok: false, wrongCode: true };
        return r;
      } catch (e) { return { ok: false, message: riderMessage(e) }; }
    }
    case 'lang': {
      // The rider's own choice wins over the one the seller picked, on every job still open.
      const lang = riderLang(req.lang);
      for (const s of await mine()) {
        if (['DELIVERED', 'CONFIRMED', 'RETURNED', 'CANCELLED'].includes(s.status)) continue;
        await client.models.Shipment.update({ id: s.id, riderLang: lang }).catch(() => undefined);
      }
      return { ok: true, lang };
    }
    case 'bankLink': {
      // A fresh link to the secure rider page, opened at the bank step. ID and bank are never typed in the chat.
      const s = await one(req.shipmentId);
      if (!s.riderFeeAgreementId) fail('NO_RIDER_PAYMENT');
      const token = randomBytes(32).toString('base64url');
      const r = await client.models.RiderAccess.create({ id: sha256(token), shipmentId: s.id, phone: s.riderPhone, expiresAt: new Date(Date.now() + RIDER_LINK_DAYS * 86_400_000).toISOString() });
      if (r.errors?.length || !r.data) fail('LINK_FAILED');
      return { ok: true, token };
    }
    default: fail('UNKNOWN_ACTION');
  }
}
