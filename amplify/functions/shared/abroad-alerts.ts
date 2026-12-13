// Alerts-Map, abroad: what the buyer is told when the seller sends their parcel overseas.

/**
 * With a packing photo, the board's alert: "Adaeze sent a packing photo · Check it matches what you agreed", which
 * also says the tracking is in. Without one, the plain tracking notice. One alert either way, never two at once.
 */
export function abroadShippedAlert(p: { sellerFirstName?: string | null; carrier: string; photos: number }) {
  const name = String(p.sellerFirstName ?? '').trim() || 'The seller';
  if (p.photos > 0) {
    return {
      heading: `${name} sent a packing photo`,
      body: `Check it matches what you agreed. ${name} also added ${p.carrier} tracking, so you can follow the parcel in Cleer. Confirm only after it arrives and you have checked it.`,
    };
  }
  return {
    heading: 'Overseas tracking added',
    body: 'The seller added a courier tracking number. Open the delivery screen for details. Confirm only after you receive and check your parcel.',
  };
}
