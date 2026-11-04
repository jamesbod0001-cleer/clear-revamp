/** Hosted cards are an optional legacy integration, never a prerequisite for v4 payments. */
export function hostedCardsEnabled(source: Record<string, string | undefined> = process.env): boolean {
  return source.FLW_HOSTED_CARDS_ENABLED === 'true';
}
export function paymentCapabilities(source: Record<string, string | undefined> = process.env) {
  const hostedCardEnabled = hostedCardsEnabled(source);
  return { hostedCardEnabled, paymentMethods: hostedCardEnabled ? ['BANK_TRANSFER', 'USSD', 'CARD'] : ['BANK_TRANSFER', 'USSD'] };
}
