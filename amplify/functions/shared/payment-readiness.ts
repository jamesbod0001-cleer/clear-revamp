/** Hold real-money initiation until the merchant webhook cutover is complete. Sandbox is unaffected. */
export function assertPaymentsAvailable(source: Record<string, string | undefined> = process.env) {
  if (source.AMPLIFY_DATA_BUSINESS_ENV === 'prod' && source.FLW_PAYMENTS_READY !== 'true') {
    const error = new Error('PAYMENTS_UNAVAILABLE|Payment setup is being completed. Please try again shortly.');
    error.name = 'PAYMENTS_UNAVAILABLE'; throw error;
  }
}
