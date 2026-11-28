import type { IdentityProvider, NinResult, CacResult } from './identity-provider';

const temporary = new Set([408, 424, 429, 500, 502, 503, 504]);
const wait = (ms: number) => new Promise<void>(resolve => setTimeout(resolve, ms));

export class DojahError extends Error {
  constructor(readonly status: number) {
    super('Dojah verification is unavailable');
    this.name = 'DojahError';
  }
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
  const base = (source.DOJAH_BASE_URL || source.IDENTITY_BASE_URL ||
    (prod ? 'https://api.dojah.io' : 'https://sandbox.dojah.io')).replace(/\/$/, '');
  if (base !== (prod ? 'https://api.dojah.io' : 'https://sandbox.dojah.io')) throw new DojahError(401);
  return { base, key: source.DOJAH_SECRET_KEY || source.IDENTITY_API_KEY || '',
    appId: source.DOJAH_APP_ID || source.IDENTITY_APP_ID || '' };
}

export class DojahIdentityProvider implements IdentityProvider {
  name = 'dojah';
  constructor(private baseUrl: string, private secretKey: string, private appId: string, private delay = wait) {}

  private async call(method: 'GET' | 'POST', path: string, body?: unknown) {
    if (!this.appId || !this.secretKey || /^Bearer\s/i.test(this.secretKey)) throw new DojahError(401);
    const headers: Record<string, string> = { Authorization: this.secretKey, AppId: this.appId, Accept: 'application/json' };
    if (method === 'POST') headers['Content-Type'] = 'application/json';
    for (let n = 0; n < 3; n++) {
      let res: Response | undefined;
      try {
        res = await fetch(`${this.baseUrl}${path}`, { method, headers, redirect: 'error',
          signal: AbortSignal.timeout(4000), ...(body ? { body: JSON.stringify(body) } : {}) });
      } catch {
        if (n === 2) throw new DojahError(408);
      }
      if (res?.status === 404) return null;
      if (res?.ok) {
        const data = await res.json().catch(() => null);
        if (!data || typeof data !== 'object' || !data.entity) throw new DojahError(502);
        return data;
      }
      if (res && (!temporary.has(res.status) || n === 2)) throw new DojahError(res.status);
      if (res) await res.body?.cancel().catch(() => undefined);
      const retryAfter = Number(res?.headers.get('Retry-After'));
      await this.delay(Math.max(250 * 2 ** n, Math.min((Number.isFinite(retryAfter) ? retryAfter : 0) * 1000, 2000)));
    }
    throw new DojahError(503);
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
    if (!e) throw new DojahError(502);
    // Dojah sandbox can return a different liveness response from the documented one.
    // Only use the alternate fields on the sandbox host and require explicit pass evidence.
    const sandbox = this.baseUrl === 'https://sandbox.dojah.io';
    const faceDetected = e.face?.face_detected ?? (sandbox ? e.face?.detected : undefined);
    const multipleFaces = e.face?.multiface_detected;
    const spoof = sandbox ? e.liveness?.spoof : undefined;
    if (multipleFaces === true) return { found: false, captureRejection: 'MULTIPLE_FACES' };
    if (faceDetected === false) return { found: false, captureRejection: 'FACE_NOT_DETECTED' };
    if (e.liveness?.liveness_check === false || spoof === true) {
      return { found: false, captureRejection: 'LIVENESS_FAILED' };
    }
    const passed = e.liveness?.liveness_check ?? (typeof spoof === 'boolean' ? !spoof : undefined);
    if (passed !== true || faceDetected !== true || multipleFaces !== false) {
      throw new DojahError(502);
    }
    const score = e.liveness.liveness_probability ?? (sandbox ? e.liveness.confidence : undefined);
    const livenessScore = typeof score === 'number' && Number.isFinite(score) && score >= 0 && score <= 100
      ? (score > 1 ? score / 100 : score) : undefined;

    const r = await this.call('POST', path, { ...body, selfie_image: image });
    if (!r) return { found: false };
    const match = r.entity.selfie_verification;
    if (typeof match?.match !== 'boolean' || typeof match.confidence_value !== 'number' ||
        !Number.isFinite(match.confidence_value) || match.confidence_value < 0 || match.confidence_value > 100) {
      throw new DojahError(502);
    }
    const person = r.entity;
    return { found: true, firstName: person.first_name ?? person.firstname, middleName: person.middle_name ?? person.middlename,
      lastName: person.last_name ?? person.surname, dob: person.date_of_birth ?? person.birthdate, nin: person.nin,
      faceMatch: match.match, faceMatchScore: match.confidence_value / 100, livenessPassed: true, livenessScore };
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
