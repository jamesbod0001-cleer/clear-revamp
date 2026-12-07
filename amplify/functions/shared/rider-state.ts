import { moveShipment } from './delivery-rules';

/** Reject late/duplicate status updates instead of overwriting a newer buyer/admin/rider state, or a reassigned rider. */
export async function moveRiderShipment(client: any, shipment: any, status: any, fields: Record<string, unknown> = {}) {
  // The rider gateway and page only ever find rider deliveries, so the rider rules apply.
  try { await moveShipment(client, { ...shipment, kind: 'RIDER' }, status, fields, { riderPhone: { eq: shipment.riderPhone } }); }
  catch { throw new Error('CHANGED|Delivery changed. Refresh and try again.'); }
}
