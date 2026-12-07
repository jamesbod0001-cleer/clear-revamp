/** Money is compared in whole kobo, never as floating-point naira. Stored amounts stay naira; convert at the edge. */
export const toKobo = (naira: number) => Math.round(naira * 100);
export const fromKobo = (kobo: number) => kobo / 100;
/** True when the naira amount is a finite number with at most two decimal places. */
export const isWholeKobo = (naira: number) => Number.isFinite(naira) && Math.abs(naira * 100 - Math.round(naira * 100)) < 1e-6;
