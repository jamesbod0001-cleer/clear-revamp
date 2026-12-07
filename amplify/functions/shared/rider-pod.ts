const eligibleAgreementStatuses = new Set(['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE']);
const eligibleShipmentStatuses = new Set(['BOOKED', 'PICKED_UP', 'IN_TRANSIT', 'OUT_FOR_DELIVERY']);

export async function riderPodLinkStatus(client: any, agreement: any): Promise<'GENUINE' | 'REVOKED' | 'NOT_FOUND'> {
  if (agreement.linkRevokedAt || !eligibleAgreementStatuses.has(agreement.status ?? '')) return 'REVOKED';
  if (!agreement.activeShipmentId) return 'NOT_FOUND';

  const { data: shipment, errors } = await client.models.Shipment.get({ id: agreement.activeShipmentId });
  if (errors?.length) throw new Error('RIDER_POD_CHECK_UNAVAILABLE|We could not check the link right now.');
  if (!shipment || shipment.agreementId !== agreement.id || shipment.method !== 'RIDER') return 'NOT_FOUND';
  return eligibleShipmentStatuses.has(shipment.status ?? '') ? 'GENUINE' : 'REVOKED';
}
