import { fail } from './auth.utils';

/**
 * KYB "Tax ID (TIN) · optional". Nigerian TINs are 8 digits, a dash and 4 digits (12345678-0001), or the newer
 * 10-digit JTB number; individuals' BVN-style 13-digit TINs are allowed too. Spaces are dropped. Empty is fine.
 */
export function cleanTin(raw: unknown): string | null {
  if (raw == null) return null;
  const v = String(raw).replace(/\s+/g, '');
  if (!v) return null;
  if (!/^(\d{8}-?\d{4}|\d{10}|\d{13})$/.test(v)) fail('INVALID_TIN', 'Enter your TIN as it appears on your FIRS certificate, for example 12345678-0001.');
  return /^\d{12}$/.test(v) ? `${v.slice(0, 8)}-${v.slice(8)}` : v;
}
