const lostRace = (errors: any[]) => errors.some(e => /ConditionalCheckFailed|conditional request failed/i.test(`${e?.errorType ?? ''} ${e?.message ?? ''}`));

/**
 * True when written, false when the condition no longer held. Anything else throws, because the write may or may not
 * have landed. The Amplify client throws the response when it carries errors, so a lost race arrives as a thrown object.
 */
const conditional = async (client: any, model: 'Promo' | 'Agreement', input: Record<string, unknown>, condition: Record<string, unknown>) => {
  let r: any;
  try {
    r = await client.graphql({
      query: `mutation Guarded($input: Update${model}Input!, $condition: Model${model}ConditionInput) { update${model}(input: $input, condition: $condition) { id } }`,
      variables: { input, condition },
    });
  } catch (thrown: any) {
    if (!Array.isArray(thrown?.errors) || !thrown.errors.length) throw thrown;
    r = thrown;
  }
  if (r?.errors?.length) {
    if (lostRace(r.errors)) return false;
    throw new Error(`${model} conditional update failed: ${r.errors.map((e: any) => e?.errorType ?? e?.message ?? 'unknown').join(', ')}`);
  }
  if (!r?.data?.[`update${model}`]?.id) throw new Error(`${model} conditional update returned no record`);
  return true;
};

/** Deals not yet paid for: collection may still start on these. */
const UNPAID = ['DRAFT', 'AWAITING_RECIPIENT', 'AWAITING_FUNDING'];

/**
 * Fee waivers are retired: Cleer never pays a deal's payment fee. A new agreement never gets one, whatever promo the
 * buyer holds or the app sends, so anything the client put on it is taken off.
 */
export async function refusePromoOnCreate(client: any, n: any) {
  if (n?.id && (n.promoId || n.feeWaived)) await client.models.Agreement.update({ id: n.id, promoId: null, feeWaived: false });
}

/**
 * Before any payment is collected, a waiver left on an unpaid deal by a retired promo is taken off, so the buyer is
 * charged the fee their deal carries and payouts, refunds and receipts later work it out the same way. Returns the
 * agreement as it now stands. A waiver can only stay on a deal that was paid while it applied.
 */
export async function dropUnpaidWaiver<T extends { id: string; feeWaived?: boolean | null; status?: string | null }>(client: any, a: T): Promise<T> {
  let current: T = a;
  for (let attempt = 0; attempt < 3; attempt++) {
    if (!current?.feeWaived || !UNPAID.includes(String(current.status ?? ''))) return current;
    if (await conditional(client, 'Agreement', { id: current.id, feeWaived: false }, { feeWaived: { eq: true }, status: { eq: current.status } })) {
      return { ...current, feeWaived: false };
    }
    // Someone changed it first (another payment attempt took the waiver off, or the deal moved on): read it again.
    const { data, errors } = await client.models.Agreement.get({ id: current.id });
    if (errors?.length || !data) break;
    current = data;
  }
  if (current && (!current.feeWaived || !UNPAID.includes(String(current.status ?? '')))) return current;
  throw new Error('WAIVER_CHECK_FAILED');
}

/**
 * What a deal paid under a retired fee-free promo already handed back to the buyer outside a refund: anything they
 * paid above the deal amount was credited to their rewards balance (id FEEBACK-<agreement>). A refund takes it off so
 * the same money never goes back twice. Zero for every other deal.
 */
export async function feeBackCredited(client: any, a: { id: string; feeWaived?: boolean | null }): Promise<number> {
  if (!a?.feeWaived) return 0;
  const { data, errors } = await client.models.CashbackCredit.get({ id: `FEEBACK-${a.id}` });
  if (errors?.length) throw new Error('FEEBACK_LOOKUP_FAILED');
  return Math.max(0, Number(data?.amount ?? 0) || 0);
}
