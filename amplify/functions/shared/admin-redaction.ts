const SECRET = /(?:hash|token|password|secret|identityId)$|^(?:nin|bvn)$/i;
const PHONE = /phone|mobile/i;
const ACCOUNT = /accountNumber|bankAccount|iban/i;
const NAME = /^(?:legalFirstName|legalLastName|firstName|lastName|riderName|accountName|recipientName)$/i;
const LOCATION = /^(?:address|lat|lng|lastLat|lastLng|accuracyM)$/;

/** Applied to the entire response, including nested agreements, delivery data and audit snapshots. */
export function redactAdmin(value: any, reveal: boolean, key = ''): any {
  if (SECRET.test(key)) return undefined;
  if (value == null) return value;
  if (typeof value === 'string' && ['before', 'after', 'payload'].includes(key)) {
    try { return JSON.stringify(redactAdmin(JSON.parse(value), reveal)); } catch { /* treat non-JSON as text */ }
  }
  if (Array.isArray(value)) return value.map(v => redactAdmin(v, reveal, key));
  if (typeof value === 'object') return Object.fromEntries(Object.entries(value).flatMap(([k, v]) => {
    const safe = redactAdmin(v, reveal, k);
    return safe === undefined ? [] : [[k, safe]];
  }));
  if (reveal) return value;
  if (LOCATION.test(key)) return undefined;
  if (/^(?:selfieKey|documentKeys|profilePicture|ip|ninHash|canonicalHash)$/i.test(key)) return undefined;
  // A yes/no flag such as phoneVerified carries no number.
  if (typeof value === 'boolean') return value;
  if (PHONE.test(key) || ACCOUNT.test(key)) return typeof value === 'string' ? `••••${value.replace(/\D/g, '').slice(-4)}` : undefined;
  if (NAME.test(key) && typeof value === 'string') return value.trim() ? `${value.trim()[0]}.` : '';
  if (/email/i.test(key) && typeof value === 'string') return '[email hidden]';
  if (typeof value === 'string' && /body|description|note|summary|message|reason|text/i.test(key)) return value
    .replace(/\b[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}\b/gi, '[email hidden]')
    .replace(/(?<![\w])\+?\d[\d ()-]{8,}\d(?![\w])/g, '[number hidden]');
  return value;
}
