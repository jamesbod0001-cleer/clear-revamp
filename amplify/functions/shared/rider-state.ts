/** Reject late/duplicate status updates instead of overwriting a newer buyer/admin/rider state. */
export async function moveRiderShipment(client: any, shipment: any, status: string, fields: Record<string, unknown> = {}) {
  const result = await client.graphql({ query: `mutation RiderShipment($input: UpdateShipmentInput!, $condition: ModelShipmentConditionInput) { updateShipment(input: $input, condition: $condition) { id status agreementId participants updatedAt } }`, variables: {
    input: { id: shipment.id, status, ...fields }, condition: { status: { eq: shipment.status }, riderPhone: { eq: shipment.riderPhone } },
  } });
  if (result.errors?.length || !result.data?.updateShipment) throw new Error('CHANGED|Delivery changed. Refresh and try again.');
}
