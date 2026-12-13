/**
 * How postcodes are written in the countries with their own address format. Mirror of postcodeProblem in
 * apps/cleer_user/lib/domain/policies/abroad_address.dart: change both together.
 */

/** US states and DC, with the first digit(s) their ZIP codes start with. */
export const US_STATE_ZIP_START: Record<string, string> = {
  Alabama: '3', Alaska: '9', Arizona: '8', Arkansas: '7', California: '9', Colorado: '8', Connecticut: '0',
  Delaware: '1', 'District of Columbia': '2', Florida: '3', Georgia: '3', Hawaii: '9', Idaho: '8', Illinois: '6',
  Indiana: '4', Iowa: '5', Kansas: '6', Kentucky: '4', Louisiana: '7', Maine: '0', Maryland: '2',
  Massachusetts: '0', Michigan: '4', Minnesota: '5', Mississippi: '3', Missouri: '6', Montana: '5',
  Nebraska: '6', Nevada: '8', 'New Hampshire': '0', 'New Jersey': '0', 'New Mexico': '8', 'New York': '01',
  'North Carolina': '2', 'North Dakota': '5', Ohio: '4', Oklahoma: '7', Oregon: '9', Pennsylvania: '1',
  'Rhode Island': '0', 'South Carolina': '2', 'South Dakota': '5', Tennessee: '3', Texas: '78', Utah: '8',
  Vermont: '0', Virginia: '2', Washington: '9', 'West Virginia': '2', Wisconsin: '5', Wyoming: '8',
};

/** Canadian provinces and territories, with the letters their postal codes start with. */
export const CA_PROVINCE_LETTERS: Record<string, string> = {
  Alberta: 'T', 'British Columbia': 'V', Manitoba: 'R', 'New Brunswick': 'E', 'Newfoundland and Labrador': 'A',
  'Northwest Territories': 'X', 'Nova Scotia': 'B', Nunavut: 'X', Ontario: 'KLMNP', 'Prince Edward Island': 'C',
  Quebec: 'GHJ', Saskatchewan: 'S', Yukon: 'Y',
};

export type PostcodeProblem = 'MISSING' | 'FORMAT' | 'WRONG_REGION';

/** A postcode as it should be written: upper case, and a Canadian one with its space (A1A 1A1). */
export function normalisePostcode(country: string, raw: unknown): string {
  const t = String(raw ?? '').trim().toUpperCase().replace(/\s+/g, ' ');
  if (country === 'CA') {
    const compact = t.replace(/ /g, '');
    return compact.length === 6 ? `${compact.slice(0, 3)} ${compact.slice(3)}` : t;
  }
  return t;
}

/** Null when the postcode is right for the country (and for the state or province, where the two must match). */
export function postcodeProblem(country: string, postcode: unknown, region?: string | null): PostcodeProblem | null {
  const p = normalisePostcode(country, postcode);
  if (!p) return 'MISSING';
  switch (country) {
    case 'US': {
      if (!/^\d{5}$/.test(p)) return 'FORMAT';
      const starts = region ? US_STATE_ZIP_START[region] : undefined;
      return starts && !starts.includes(p[0]) ? 'WRONG_REGION' : null;
    }
    case 'CA': {
      if (!/^[ABCEGHJ-NPRSTVXY]\d[ABCEGHJ-NPRSTV-Z] \d[ABCEGHJ-NPRSTV-Z]\d$/.test(p)) return 'FORMAT';
      const letters = region ? CA_PROVINCE_LETTERS[region] : undefined;
      return letters && !letters.includes(p[0]) ? 'WRONG_REGION' : null;
    }
    case 'DE': return /^\d{5}$/.test(p) ? null : 'FORMAT';
    case 'GB': return /^[A-Z]{1,2}\d[A-Z\d]? ?\d[A-Z]{2}$/.test(p) ? null : 'FORMAT';
    default: return /^[A-Z0-9 -]{2,12}$/.test(p) ? null : 'FORMAT';
  }
}

/** What the person is told when a postcode is refused. */
export function postcodeMessage(country: string, problem: PostcodeProblem): string {
  if (problem === 'WRONG_REGION') return country === 'US' ? 'That ZIP code is not in the state you chose.' : 'That postal code is not in the province you chose.';
  if (problem === 'MISSING') return 'Enter the postcode.';
  switch (country) {
    case 'US': return 'Enter the 5-digit ZIP code.';
    case 'CA': return 'Enter the postal code like A1A 1A1.';
    case 'DE': return 'Enter the 5-digit PLZ.';
    default: return 'Check the postcode.';
  }
}
