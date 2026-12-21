import type { BvnRecord, IdentityProvider, NinResult, CacResult } from './identity-provider';

const temporary = new Set([408, 424, 429, 500, 502, 503, 504]);
const wait = (ms: number) => new Promise<void>(resolve => setTimeout(resolve, ms));

const SANDBOX_BASE = 'https://sandbox.dojah.io';
const firstText = (...values: unknown[]) => values.find((v): v is string => typeof v === 'string' && v.trim() !== '');

/**
 * Selfie match threshold sent to Dojah (50–100; Dojah's own default is 90). Dojah sets `selfie_verification.match`
 * from it, and verify-identity uses the same number as its pass mark, so the flag and our decision always agree.
 * Scores from 80 up to this go to manual review; below 80 fail.
 */
export const SELFIE_MATCH_THRESHOLD = 90;

/**
 * Time allowed for the charged NIN/BVN + selfie check, retries included. The registry behind it is often slow, and
 * with the liveness call before it the whole request must still finish inside the API's 30 seconds.
 */
const ID_CHECK_BUDGET_MS = 12_000;

/** `detail` names what was wrong for the logs only; it never holds provider data, images or ID numbers. */
export class DojahError extends Error {
  constructor(readonly status: number, readonly detail?: string) {
    super('Dojah verification is unavailable');
    this.name = 'DojahError';
  }
}

/**
 * The error text of a Dojah 404, safe to log: numbers of 6 or more digits (ID numbers, phones) and long tokens
 * (images, keys) are masked, and it is cut short.
 */
export function notFoundNote(body: string): string {
  let text = body;
  try {
    const data = JSON.parse(body);
    const value = data?.error ?? data?.message ?? data?.entity?.error ?? data?.entity?.message ?? data;
    text = typeof value === 'string' ? value : JSON.stringify(value);
  } catch { /* plain text */ }
  return (text || 'empty body').replace(/[A-Za-z0-9+/=_-]{40,}/g, '[token]').replace(/\d{6,}/g, '[number]').slice(0, 200);
}

function jpegBase64(image: Buffer) {
  const dataUri = 'data:image/jpeg;base64,';
  if (!image.subarray(0, dataUri.length).equals(Buffer.from(dataUri))) return image.toString('base64');
  const encoded = image.subarray(dataUri.length).toString('ascii');
  if (!encoded || !/^[A-Za-z0-9+/]+={0,2}$/.test(encoded)) throw new DojahError(400);
  return encoded;
}

export function dojahConfiguration(source: NodeJS.ProcessEnv = process.env) {
  // IDENTITY_SANDBOX is set only by testing-branch deploys (see identitySandbox); it never reaches production.
  const prod = source.AMPLIFY_DATA_BUSINESS_ENV === 'prod' && source.IDENTITY_SANDBOX !== 'true';
  // IDENTITY_LIVE_ON_TESTING is likewise set only by a testing-branch deploy (see identityLiveOnTesting): real ID checks
  // while payments stay in the sandbox. Never together with the sandbox switch.
  const live = prod || (source.IDENTITY_LIVE_ON_TESTING === 'true' && source.IDENTITY_SANDBOX !== 'true');
  const expected = live ? 'https://api.dojah.io' : 'https://sandbox.dojah.io';
  const base = (source.DOJAH_BASE_URL || source.IDENTITY_BASE_URL || expected).replace(/\/$/, '');
  if (base !== expected) throw new DojahError(401);
  return { base, key: source.DOJAH_SECRET_KEY || source.IDENTITY_API_KEY || '',
    appId: source.DOJAH_APP_ID || source.IDENTITY_APP_ID || '' };
}

export class DojahIdentityProvider implements IdentityProvider {
  name = 'dojah';
  /** Dojah's own words for its last 404, for the logs: on the ID + selfie checks a 404 has come back for people its dashboard shows as found. */
  lastNotFoundNote?: string;
  constructor(private baseUrl: string, private secretKey: string, private appId: string, private delay = wait) {}

  /** `charged` calls get one time budget and are never sent again once a request may have reached the provider. */
  private async call(method: 'GET' | 'POST', path: string, body?: unknown, charged = false) {
    if (!this.appId || !this.secretKey || /^Bearer\s/i.test(this.secretKey)) {
      throw new DojahError(401, !this.appId ? 'missing_app_id' : !this.secretKey ? 'missing_secret_key' : 'bearer_prefix');
    }
    const headers: Record<string, string> = { Authorization: this.secretKey, AppId: this.appId, Accept: 'application/json' };
    if (method === 'POST') headers['Content-Type'] = 'application/json';
    const deadline = Date.now() + ID_CHECK_BUDGET_MS;
    for (let n = 0; n < 3; n++) {
      let res: Response | undefined;
      const timeout = charged ? deadline - Date.now() : 4000;
      if (timeout <= 0) throw new DojahError(408, `budget:${path.split('?')[0]}`);
      try {
        res = await fetch(`${this.baseUrl}${path}`, { method, headers, redirect: 'error',
          signal: AbortSignal.timeout(timeout), ...(body ? { body: JSON.stringify(body) } : {}) });
      } catch {
        if (charged || n === 2) throw new DojahError(408, `network:${path.split('?')[0]}`);
      }
      if (res?.status === 404) {
        this.lastNotFoundNote = notFoundNote(await res.text().catch(() => ''));
        return null;
      }
      if (res?.ok) {
        const data = await res.json().catch(() => null);
        if (!data || typeof data !== 'object' || !data.entity) throw new DojahError(502, `no_entity:${path.split('?')[0]}`);
        return data;
      }
      if (res && (!temporary.has(res.status) || n === 2)) throw new DojahError(res.status, `http:${path.split('?')[0]}`);
      if (res) await res.body?.cancel().catch(() => undefined);
      const retryAfter = Number(res?.headers.get('Retry-After'));
      await this.delay(Math.max(250 * 2 ** n, Math.min((Number.isFinite(retryAfter) ? retryAfter : 0) * 1000, 2000)));
    }
    throw new DojahError(503);
  }

  /** BVN Basic (GET /api/v1/kyc/bvn/full): the bank's record, including phone_number1 and phone_number2. */
  async lookupBvn(bvn: string): Promise<BvnRecord> {
    if (!/^\d{11}$/.test(bvn)) return { found: false };
    const r = await this.call('GET', `/api/v1/kyc/bvn/full?bvn=${bvn}`, undefined, true);
    if (!r) return { found: false };
    const e = r.entity;
    const phones = [e.phone_number1, e.phone_number2].filter((p: unknown): p is string => typeof p === 'string' && p.trim() !== '');
    return { found: true, phones, firstName: e.first_name, lastName: e.last_name, dob: e.date_of_birth,
      middleName: e.middle_name ?? undefined, state: firstText(e.state_of_residence, e.state_of_origin) };
  }

  async verifyBvnWithSelfie(bvn: string, selfie: Buffer): Promise<NinResult> {
    return this.idWithSelfie('/api/v1/kyc/bvn/verify', { bvn }, selfie);
  }

  async verifyNinWithSelfie(nin: string, selfie: Buffer): Promise<NinResult> {
    return this.idWithSelfie('/api/v1/kyc/nin/verify', { nin }, selfie);
  }

  private async idWithSelfie(path: string, body: Record<string, string>, selfie: Buffer): Promise<NinResult> {
    const image = jpegBase64(selfie);
    const livenessPath = process.env.IDENTITY_LIVENESS_PATH || '/api/v1/ml/liveness';
    if (!/^\/api\/v1\/[a-z0-9/]+$/.test(livenessPath)) throw new DojahError(401);
    const live = await this.call('POST', livenessPath, { image });
    const e = live?.entity;
    if (!e) throw new DojahError(502, 'liveness_no_entity');
    let livenessScore: number | undefined;
    if (this.baseUrl === SANDBOX_BASE && typeof e.liveness?.liveness_check !== 'boolean') {
      // Dojah's sandbox answers every image with one canned reply ({ face: { detected }, liveness: { spoof: true,
      // confidence } }), even an image with no face in it, so that reply says nothing about the selfie. On the sandbox
      // host only, accept the canned shape as "no verdict" and go on to the NIN check. The live host never reaches
      // here (dojahConfiguration refuses the sandbox URL in production) and always needs the documented fields below.
      if (typeof e.liveness?.spoof !== 'boolean') throw new DojahError(502, 'sandbox_liveness_shape');
    } else {
      const faceDetected = e.face?.face_detected;
      const multipleFaces = e.face?.multiface_detected;
      if (multipleFaces === true) return { found: false, captureRejection: 'MULTIPLE_FACES' };
      if (faceDetected === false) return { found: false, captureRejection: 'FACE_NOT_DETECTED' };
      if (e.liveness?.liveness_check === false) return { found: false, captureRejection: 'LIVENESS_FAILED' };
      if (e.liveness?.liveness_check !== true || faceDetected !== true || multipleFaces !== false) {
        throw new DojahError(502, `liveness_shape:check=${typeof e.liveness?.liveness_check},face=${typeof faceDetected},multi=${typeof multipleFaces}`);
      }
      const score = e.liveness.liveness_probability;
      livenessScore = typeof score === 'number' && Number.isFinite(score) && score >= 0 && score <= 100
        ? (score > 1 ? score / 100 : score) : undefined;
    }

    const r = await this.call('POST', path, { ...body, selfie_image: image, threshold: SELFIE_MATCH_THRESHOLD }, true);
    // Dojah has answered 404 here for people its own dashboard shows as found (11 Dec 2026), so a 404 is not proof
    // the number is wrong: the caller confirms it with lookupNin. The selfie did pass liveness above.
    if (!r) return { found: false, providerNote: this.lastNotFoundNote, livenessPassed: true, livenessScore };
    const match = r.entity.selfie_verification;
    if (typeof match?.match !== 'boolean' || typeof match.confidence_value !== 'number' ||
        !Number.isFinite(match.confidence_value) || match.confidence_value < 0 || match.confidence_value > 100) {
      throw new DojahError(502, `selfie_shape:match=${typeof match?.match},confidence=${typeof match?.confidence_value}`);
    }
    const person = r.entity;
    return { found: true, firstName: person.first_name ?? person.firstname, middleName: person.middle_name ?? person.middlename,
      lastName: person.last_name ?? person.surname, dob: person.date_of_birth ?? person.birthdate, nin: person.nin,
      faceMatch: match.match, faceMatchScore: match.confidence_value / 100, livenessPassed: true, livenessScore };
  }

  /** NIN lookup without a selfie (GET /api/v1/kyc/nin): confirms whether the register holds the number at all. */
  async lookupNin(nin: string): Promise<NinResult> {
    if (!/^\d{11}$/.test(nin)) return { found: false };
    const r = await this.call('GET', `/api/v1/kyc/nin?nin=${nin}`, undefined, true);
    if (!r) return { found: false, providerNote: this.lastNotFoundNote };
    const e = r.entity;
    return { found: true, firstName: e.first_name ?? e.firstname, middleName: e.middle_name ?? e.middlename,
      lastName: e.last_name ?? e.surname, dob: e.date_of_birth ?? e.birthdate, nin,
      state: firstText(e.residence_state, e.state_of_residence, e.self_origin_state, e.state_of_origin),
      photo: typeof e.photo === 'string' && e.photo.length > 100 ? e.photo.replace(/^data:image\/\w+;base64,/, '') : undefined };
  }

  async lookupCac(type: 'BN' | 'RC', number: string, includeAffiliates = false): Promise<CacResult> {
    const q = new URLSearchParams({ rc_number: number, company_type: type === 'BN' ? 'BUSINESS_NAME' : 'COMPANY' });
    const basic = await this.call('GET', `/api/v1/kyc/cac/basic?${q}`);
    if (!basic) return { found: false };
    if (typeof basic.entity.company_name !== 'string' || !basic.entity.company_name.trim()) throw new DojahError(502);
    const status = typeof basic.entity.status === 'string' ? basic.entity.status.trim().toUpperCase() : 'UNKNOWN';
    const adv = includeAffiliates && status === 'ACTIVE' ? await this.call('GET', `/api/v1/kyc/cac/advance?${q}`) : null;
    return { found: true, type, name: basic.entity.company_name.trim(), status,
      people: (Array.isArray(adv?.entity?.affiliates) ? adv.entity.affiliates : []).map((a: any) => ({
        name: `${a.first_name ?? ''} ${a.last_name ?? ''}`.trim(), role: String(a.affiliate_type ?? '').toLowerCase(),
      })) };
  }

  async resolveAccountName(accountNumber: string, bankCode: string): Promise<string | null> {
    if (!/^\d{10}$/.test(accountNumber) || !/^\d{3,6}$/.test(bankCode)) throw new DojahError(400);
    const q = new URLSearchParams({ account_number: accountNumber, bank_code: bankCode });
    const result = await this.call('GET', `/api/v1/general/account?${q}`);
    if (!result) return null;
    if (result.entity.account_number !== accountNumber ||
        typeof result.entity.account_name !== 'string' || !result.entity.account_name.trim()) throw new DojahError(502);
    return result.entity.account_name.trim();
  }
}
