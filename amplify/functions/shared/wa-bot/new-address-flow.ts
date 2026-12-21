import { nigerianState } from '../nigerian-states';
import type { WhatsAppInteractive } from '../termii-whatsapp';

/**
 * The buyer changes the delivery address in the chat (CEO, 21 Dec 2026), the same change as in the app: the app's own
 * delivery function, run as the buyer, so the same rules apply. Offered on a deal only when that function says the
 * buyer may: after paying and before booking (changeAddress, shared/paid-address-change.ts), once before the first try,
 * or on the way back after the rider couldn't deliver (newAddress, shared/rider-new-address.ts).
 */
export interface NewAddressDeps {
  /** Whether this buyer may change the address on this deal now. */
  can(userId: string, dealId: string): Promise<boolean>;
  /** Sends the new address. Throws the app's "CODE|message" on refusal. */
  give(userId: string, dealId: string, dropoff: { address: string; state: string; phone: string }): Promise<{ area: string; km: number | null; extra: number | null; pending?: boolean; extraId?: string | null; stage?: 'beforeBooking' }>;
}

type Row = Record<string, any>;
type Session = { step: string; draft?: Row; dealId?: string; options?: string[] };
type Out = { text: string; interactive?: WhatsAppInteractive };
export const NA_ADDR = 'na_addr', NA_CONFIRM = 'na_confirm';
export const NA_TITLE = 'Change address';
const EXAMPLE = 'Example: 14 Allen Avenue, Ikeja, Lagos';
const naira = (n: number) => `₦${Math.round(n).toLocaleString('en-NG')}`;
const refusal = (e: any) => { const m = /^([A-Z_0-9]+)\|(.{1,200})$/s.exec(String(e?.message ?? '')); return m && !/^[A-Z_0-9]+$/.test(m[2]) ? m[2] : null; };

/** Asks for the address in one message, as the chat checkout does. */
export function askNewAddress(dealId: string, code: string, lead = `*New delivery address · ${code}*`): { out: Out[]; session: Session } {
  return { out: [{ text: [lead, `Send the street, the area and the state in one message, with commas between them. Add a landmark if it helps. ${EXAMPLE}`, '',
    'If it’s far from the first address, you pay a small extra first, and get it all back if the rider doesn’t deliver. The rider can still say no.',
    'Reply *CANCEL* to stop.'].join('\n') }], session: { step: NA_ADDR, dealId, draft: { code } } };
}

/** The buyer's typed address (step na_addr), then their YES (step na_confirm). Null when the message isn't for this flow. */
export async function newAddressTurn(text: string, choice: string | undefined, session: Session | null, userId: string, number: string, d: NewAddressDeps,
  link: (path: string) => string): Promise<{ out: Out[]; session: Session | null } | null> {
  if (!session || ![NA_ADDR, NA_CONFIRM].includes(session.step) || !session.dealId) return null;
  const dealId = session.dealId, code = String(session.draft?.code ?? '');
  if (/^(cancel|stop|no)[.! ]*$/i.test(text.trim()) || choice === 'wa_na_no') return { out: [{ text: 'Okay, the address stays as it was.' }], session: null };
  if (session.step === NA_ADDR) {
    if (choice) return null;
    const parts = text.split(',').map(x => x.trim()).filter(Boolean);
    const state = parts.length > 1 ? nigerianState(parts.at(-1)!) : null;
    const address = parts.slice(0, -1).join(', ').slice(0, 200);
    if (!state || address.length < 8) return askNewAddress(dealId, code, 'I need the street, the area and the state.');
    const confirm: WhatsAppInteractive = { kind: 'buttons', header: `Deal ${code}`, body: `*Change the delivery address to this?*\n${address}, ${state}`,
      options: [{ id: 'wa_na_yes', title: 'Yes, send it' }, { id: 'wa_na_no', title: 'No, keep it' }] };
    return { out: [{ text: confirm.body, interactive: confirm }], session: { step: NA_CONFIRM, dealId, draft: { code, address, state }, options: ['wa_na_yes', 'wa_na_no'] } };
  }
  if (choice !== 'wa_na_yes' && !/^(yes|y|ok|send)[.! ]*$/i.test(text.trim())) return null;
  try {
    const r = await d.give(userId, dealId, { address: session.draft!.address, state: session.draft!.state, phone: number });
    // Before anything is booked: the seller prices the new address (shared/paid-address-change.ts).
    if (r.stage === 'beforeBooking') return { out: [{ text: `*Address changed* ✅\nThe seller is told and prices delivery to the new address in ${r.area}. If it costs more than you paid, they may ask you to top up; anything left over comes back to you.` }], session: null };
    const where = r.km != null ? ` (${r.km} km away)` : '';
    if (r.extra && r.extra > 0) {
      const pay = r.extraId ? link(`/agreements/details/${r.extraId}?action=pay`) : link(`/agreements/details/${dealId}?tab=delivery`);
      return { out: [{ text: [`*Pay ${naira(r.extra)} for the new address*`, `${r.area}${where} is further than the rider can go for free.`,
        `Pay within 15 minutes and your rider is sent there. If you don’t, ${r.pending ? 'it goes to the first address' : 'the parcel goes back to the seller'}. You get it all back if they don’t deliver.`, '',
        `*Pay securely:*\n${pay}`].join('\n') }], session: null };
    }
    return { out: [{ text: `*Sent to your rider* ✅\nThe new address in ${r.area}${where} is on their page now. ${r.pending === false ? 'If they can’t go there, they bring it to the first address and you’re told.' : 'They choose whether to turn round, and you’re told.'}` }], session: null };
  } catch (e) {
    return { out: [{ text: `${refusal(e) ?? 'That didn’t go through.'}\n\nYou can also change it in Cleer: ${link(`/agreements/details/${dealId}?tab=delivery`)}` }], session: null };
  }
}
