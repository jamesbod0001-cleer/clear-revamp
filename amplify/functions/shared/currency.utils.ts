/**
 * Standardizes currency formatting to ensure consistency
 * across all backend-generated activity records.
 */
export function formatCurrency(amount: number, currencyCode: string): string {
    // We map code to symbol, then format as string
    const symbol = currencyCode === 'NGN' ? '₦' : currencyCode;

    // Add commas for thousands and 2 decimal places for financial accuracy
    const formattedAmount = amount.toLocaleString('en-NG', {
        minimumFractionDigits: 2,
        maximumFractionDigits: 2,
    });

    return `${symbol} ${formattedAmount}`;
}

/** An amount in plain words for a sentence: ₦1,500 (kobo only when there are any). */
export function plainMoney(amount: number, currencyCode: string): string {
    if (currencyCode !== 'NGN') return formatCurrency(amount, currencyCode);
    return `₦${amount.toLocaleString('en-NG', { minimumFractionDigits: Number.isInteger(amount) ? 0 : 2, maximumFractionDigits: 2 })}`;
}
