import { createActivityRecord } from './activity.utils';
import { kindOf } from './delivery-rules';
import { listAll } from './list-all';
import { RULES } from './rules';

const H = 3_600_000;
/**
 * Once a day, for deals with a delivery under way: things that stall without anyone noticing. Each alarm fires once
 * per deal (remembered in remindersSent), tells both sides in plain words, and opens a case for staff where a person
 * has to act. Nothing here moves money: a stalled delivery stays held until someone decides.
 *
 * - Bus late: a day after the expected arrival, the buyer is asked whether it has arrived; three days after, staff.
 * - Bus silent buyer: three days after the expected arrival with the waybill on file, staff call the park and can release.
 * - Courier no-show: booked through Cleer but not collected a day later.
 * - Courier quiet: on its way but no tracking update for two days.
 * - Courier lost (Edge-Del-Lost): still no update when the courier's time to find it has passed. Staff declare it lost:
 *   the buyer is refunded from the held money, and Cleer claims the item's value from the courier's cover for the seller.
 */
/** Tracking steps a courier sends; a location ping or a note from a person isn't the courier moving it. */
const MOVING = ['PICKED_UP', 'IN_TRANSIT', 'OUT_FOR_DELIVERY'];

/**
 * For both sides of a deal: when the courier last moved a parcel that has since gone quiet, once the daily watch has
 * flagged it (COURIER_QUIET in remindersSent) and the parcel still hasn't moved on. Null otherwise.
 */
export function courierQuietSince(agreement: any, shipment: any, events: any[]): string | null {
  if (!shipment || kindOf(shipment) !== 'COURIER_BOOKED' || !MOVING.includes(shipment.status)) return null;
  if (!(Array.isArray(agreement?.remindersSent) && agreement.remindersSent.includes('COURIER_QUIET'))) return null;
  const last = Math.max(0, ...events.filter(e => e.type !== 'LOCATION').map(e => Date.parse(e.occurredAt ?? e.createdAt ?? '') || 0));
  return last > 0 ? new Date(last).toISOString() : null;
}

/** From the last real scan: quiet time, then the courier's time to find it. */
export const courierFindDeadlineMs = () => RULES.delivery.courierQuietMs + RULES.delivery.courierFindMs;

export async function watchDeliveries(client: any, agreements: any[], now = Date.now()) {
  for (const a of agreements) {
    if (!a.activeShipmentId) continue;
    try {
      const s = (await client.models.Shipment.get({ id: a.activeShipmentId })).data;
      if (!s) continue;
      const kind = kindOf(s), sent: string[] = Array.isArray(a.remindersSent) ? [...a.remindersSent] : [];
      const once = async (key: string, run: () => Promise<void>) => {
        if (sent.includes(key)) return;
        await run();
        sent.push(key);
        await client.models.Agreement.update({ id: a.id, remindersSent: sent });
      };
      const tell = (userId: string | null | undefined, heading: string, text: string) => userId ? createActivityRecord(client, userId, 'DELIVERY', heading, text, a.id, undefined, a.description) : Promise.resolve();
      const caseFor = (kindName: string, summary: string, suggestedAction: string) => client.models.ExceptionCase.create({ kind: kindName, severity: 'MEDIUM', status: 'OPEN', agreementId: a.id, userId: a.recipientId, summary, suggestedAction, createdAt: new Date(now).toISOString() });

      if (kind === 'BUS' && ['IN_TRANSIT', 'AT_PARK'].includes(s.status)) {
        const expected = Date.parse(s.busExpectedAt ?? '') || Date.parse(s.createdAt ?? '') + 3 * 24 * H;
        if (now > expected + 24 * H) await once('BUS_LATE_ASK', async () => {
          await tell(a.senderId, 'Has your parcel arrived?', `It was expected at ${s.destinationPark ?? 'the park'} by now. If you collected it, confirm in the app. If not, call the park agent${s.busAgentPhone ? ` on ${s.busAgentPhone}` : ''} or report a problem.`);
          await tell(a.recipientId, 'Bus parcel not confirmed yet', 'The buyer hasn’t confirmed collecting the parcel. Check with the bus park, and send the buyer the waybill number if they need it.');
        });
        if (now > expected + 72 * H) await once('BUS_STAFF', async () => {
          await caseFor('SILENT_BUYER', `Bus parcel unconfirmed 3 days after expected arrival (${s.busCompany ?? 'bus'}, waybill ${s.waybillNumber ?? '?'})`,
            'Call the park agent to check whether the parcel was collected and by whom. If it was collected, use “Park confirmed” and release; if it is lost, decide the dispute.');
          await tell(a.recipientId, 'Cleer is checking with the park', 'Cleer will call the bus park about your parcel. You’ll be told what happens next.');
        });
      }
      if (kind === 'COURIER_BOOKED' && s.status === 'BOOKED' && now - Date.parse(s.createdAt ?? '') > 24 * H) await once('COURIER_NO_SHOW', async () => {
        await caseFor('DELIVERY_BOOKING', `Courier ${s.provider ?? ''} booked but not collected after a day (ref ${s.providerRef ?? '?'})`,
          'Chase the courier. If they won’t come, cancel the booking with them, record any refund, and let the seller book again.');
        await tell(a.recipientId, 'The courier hasn’t collected yet', 'Cleer is chasing the courier. If they don’t come soon you can ask Cleer to cancel and book again.');
        await tell(a.senderId, 'Your parcel hasn’t been collected yet', 'The courier hasn’t picked it up from the seller. Cleer is chasing it; your money stays held.');
      });
      // The last real tracking step (polling touches the shipment every few minutes, so its own timestamp says nothing).
      const quietCandidate = kind === 'COURIER_BOOKED' && ['PICKED_UP', 'IN_TRANSIT', 'OUT_FOR_DELIVERY'].includes(s.status) && !sent.includes('COURIER_LOST');
      const lastMove = quietCandidate ? Math.max(0, ...(await listAll<any>(nextToken => client.models.DeliveryEvent.deliveryEventsByShipment({ shipmentId: s.id }, { nextToken })))
        .filter(e => e.type !== 'LOCATION').map(e => Date.parse(e.occurredAt ?? e.createdAt ?? '') || 0)) : NaN;
      if (quietCandidate && lastMove > 0 && now - lastMove > RULES.delivery.courierQuietMs) await once('COURIER_QUIET', async () => {
        await caseFor('COURIER_LOST', `No tracking update from ${s.provider ?? 'the courier'} for 2 days (ref ${s.providerRef ?? '?'})`, 'Ask the courier where the parcel is. If it is lost, open a claim with them and decide the dispute.');
        await tell(a.senderId, 'No news from the courier', 'The courier hasn’t updated the tracking for two days. Cleer is checking with them; your money stays held.');
        await tell(a.recipientId, 'No news from the courier', 'The courier hasn’t updated the tracking for two days. Cleer is checking with them.');
      });
      if (quietCandidate && sent.includes('COURIER_QUIET') && lastMove > 0 && now - lastMove > courierFindDeadlineMs()) await once('COURIER_LOST', async () => {
        await client.models.ExceptionCase.create({ kind: 'COURIER_LOST', severity: 'HIGH', status: 'OPEN', agreementId: a.id, userId: a.recipientId,
          summary: `Parcel lost: ${s.provider ?? 'the courier'} has not found it ${RULES.delivery.courierFindMs / H} hours after it went quiet (ref ${s.providerRef ?? '?'})`,
          suggestedAction: 'Confirm with the courier that it is lost. Close the delivery (mark the courier cost refunded if they refund it), refund the buyer with reason “Parcel lost by the courier”, and claim the item’s value from the courier’s cover. Pay the seller what the courier pays. If it turns up, let the delivery carry on.',
          createdAt: new Date(now).toISOString() });
        await tell(a.senderId, 'The courier couldn’t find your parcel', 'Cleer is refunding you from the money that was held. You’ll get a message when it’s sent.');
        await tell(a.recipientId, 'The courier couldn’t find the parcel', 'Cleer is claiming from the courier’s cover for you. What the courier pays comes to you.');
      });
    } catch { /* one deal's failure never stops the others; it is retried tomorrow */ }
  }
}
