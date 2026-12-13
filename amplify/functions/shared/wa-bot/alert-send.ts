import type { WhatsAppInteractive } from '../termii-whatsapp';
import { cardUrl } from '../wa-card';
import { dealAlertCard, dealAlertPicture, isDealAlertHeading, type AlertContext } from './seller-cards';
import type { WaSession } from './store';

type Activity = { userId?: unknown; heading?: unknown; supportingText?: unknown; entityId?: unknown; formattedAmount?: unknown; description?: unknown };

export interface AlertSendDeps {
  /** The number's open chat session, if they wrote recently (inside WhatsApp's 24 hours). */
  session(to: string): Promise<WaSession | null>;
  saveSession(to: string, session: WaSession): Promise<void>;
  /** The deal and the other side's name, read only for a deal alert. */
  context(): Promise<AlertContext>;
  image(to: string, url: string, caption: string): Promise<unknown>;
  interactive(to: string, message: WhatsAppInteractive): Promise<unknown>;
  template(to: string, id: string, data: Record<string, string>): Promise<unknown>;
  templateMedia(to: string, id: string, data: Record<string, string>, url: string): Promise<unknown>;
  /** https://<site>/wa, or '' for no cards. */
  cardBase: string;
  /** WA_CARD_KEY: the deal's amount on the card. Empty: the card without the amount. */
  cardKey: string;
  /** WA_TPL_UPDATE: `cleer_deal_update` ({{1}} first name, {{2}} title, {{3}} detail; text in docs/WHATSAPP-TERMII.md). */
  updateTemplate: string;
  /** WA_TPL_UPDATE_CARD: the same words under a picture header (the deal's card). Empty until Meta approves it. */
  updateCardTemplate?: string;
}

const NOT_READY = new Set(['WHATSAPP_SUPPORT_NOT_READY', 'WHATSAPP_MEDIA_REFUSED']);
// A chat in the middle of a flow (starting a deal, signing up, a voice note) keeps its own numbered choices.
const atMenu = (s: WaSession) => !s.step || s.step === 'menu';

/**
 * A deal update on WhatsApp, in the "Deal created" design wherever WhatsApp allows it:
 * - chat open (they wrote in the last 30 minutes): the alert on its card, the buttons as numbered replies; while they
 *   are in the middle of something else, or without cards, the alert with buttons as before;
 * - otherwise: the approved update template, with the card as its picture once that template (WA_TPL_UPDATE_CARD) is
 *   approved and set, else the text one.
 */
export async function sendWhatsAppAlert(to: string, firstName: string, activity: Activity, deps: AlertSendDeps)
  : Promise<'card' | 'buttons' | 'card-template' | 'template'> {
  const heading = String(activity.heading ?? 'Deal update');
  const alert = isDealAlertHeading(heading);
  const session = alert ? await deps.session(to) : null;
  const ctx = alert && (session || deps.updateCardTemplate) ? await deps.context() : {};
  if (session) {
    const picture = atMenu(session) ? dealAlertPicture(activity, ctx) : null;
    const url = picture ? cardUrl(picture.card, deps.cardBase, deps.cardKey) : '';
    if (picture && url) {
      // Saved first: if the card arrives, a typed 1 or 2 must already do what it says.
      await deps.saveSession(to, { step: 'menu', options: picture.options });
      try { await deps.image(to, url, picture.caption); return 'card'; }
      catch (e: any) { if (!NOT_READY.has(e?.message)) throw e; }
    }
    const card = dealAlertCard(activity, ctx);
    if (card) {
      try { await deps.interactive(to, card); return 'buttons'; }
      catch (e: any) { if (!NOT_READY.has(e?.message)) throw e; }
    }
  }
  const data = { '1': firstName.slice(0, 40) || 'there', '2': heading.slice(0, 120),
    '3': String(activity.supportingText ?? '').slice(0, 250) || 'Open Cleer for details.' };
  const picture = alert && deps.updateCardTemplate ? dealAlertPicture(activity, ctx) : null;
  const url = picture ? cardUrl(picture.card, deps.cardBase, deps.cardKey) : '';
  if (deps.updateCardTemplate && url) { await deps.templateMedia(to, deps.updateCardTemplate, data, url); return 'card-template'; }
  await deps.template(to, deps.updateTemplate, data);
  return 'template';
}
