import type { IdentityProvider, NinResult, CacResult } from './identity-provider';

/**
 * Dojah adapter (https://docs.dojah.io).
 *  - NIN + selfie:  POST /api/v1/kyc/nin/verify  { nin, selfie_image (base64, no data: prefix) }
 *                   → entity.{first_name,middle_name,last_name,date_of_birth, selfie_verification.{confidence_value,match}}
 *  - CAC basic:     GET  /api/v1/kyc/cac/basic?rc_number&company_type      → entity.{company_name,status,type_of_company}
 *  - CAC advance:   GET  /api/v1/kyc/cac/advance?rc_number&company_type    → entity.affiliates[{first_name,last_name,affiliate_type}]
 * Auth headers: Authorization: <secret key> (no "Bearer"), AppId: <app id>.
 * Env: IDENTITY_PROVIDER=dojah, IDENTITY_BASE_URL=https://api.dojah.io (sandbox: https://sandbox.dojah.io),
 *      secrets IDENTITY_API_KEY (secret key), IDENTITY_APP_ID.
 * Liveness: Dojah's selfie match does not return a liveness score. Set IDENTITY_LIVENESS_PATH to your plan's
 * liveness endpoint to enforce it server-side; missing/invalid evidence is rejected.
 */
export class DojahIdentityProvider implements IdentityProvider {
  name = 'dojah';
  constructor(private baseUrl: string, private secretKey: string, private appId: string) {}

  private headers() { return { Authorization: this.secretKey, AppId: this.appId, 'Content-Type': 'application/json', Accept: 'application/json' }; }

  private async call(method: 'GET' | 'POST', path: string, body?: unknown) {
    const res = await fetch(`${this.baseUrl}${path}`, { method, headers: this.headers(), body: body ? JSON.stringify(body) : undefined });
    if (res.status === 404) return null;
    const json: any = await res.json().catch(() => ({}));
    if (!res.ok) {
      const e = new Error(json?.error ?? json?.message ?? `Dojah HTTP ${res.status}`);
      e.name = res.status === 402 ? 'PROVIDER_BALANCE' : 'PROVIDER_ERROR';
      throw e;
    }
    return json;
  }

  /** v6 · BVN + selfie: POST /api/v1/kyc/bvn/verify { bvn, selfie_image } → same entity shape as NIN. */
  async verifyBvnWithSelfie(bvn: string, selfieJpeg: Buffer): Promise<NinResult> {
    return this.idWithSelfie('/api/v1/kyc/bvn/verify', { bvn, selfie_image: selfieJpeg.toString('base64') }, selfieJpeg);
  }

  async verifyNinWithSelfie(nin: string, selfieJpeg: Buffer): Promise<NinResult> {
    return this.idWithSelfie('/api/v1/kyc/nin/verify', { nin, selfie_image: selfieJpeg.toString('base64') }, selfieJpeg);
  }

  private async idWithSelfie(path: string, body: Record<string, string>, selfieJpeg: Buffer): Promise<NinResult> {
    const r = await this.call('POST', path, body);
    const e = r?.entity;
    if (!e || !(e.first_name ?? e.firstname)) return { found: false };
    const conf = e.selfie_verification?.confidence_value;
    let liveness = 0;
    if (process.env.IDENTITY_LIVENESS_PATH) {
      const l = await this.call('POST', process.env.IDENTITY_LIVENESS_PATH, { image: selfieJpeg.toString('base64') }).catch(() => null);
      const s = l?.entity?.liveness?.liveness_probability ?? l?.entity?.liveness_probability ?? l?.entity?.score;
      liveness = typeof s !== 'number' || !Number.isFinite(s) || s < 0 || s > 100 ? 0 : (s > 1 ? s / 100 : s);
    }
    return {
      found: true, firstName: e.first_name ?? e.firstname, middleName: e.middle_name ?? e.middlename, lastName: e.last_name ?? e.surname, dob: e.date_of_birth ?? e.birthdate,
      nin: e.nin,
      faceMatchScore: typeof conf === 'number' && Number.isFinite(conf) && conf >= 0 && conf <= 100 ? conf / 100 : 0,
      livenessScore: liveness, ref: r.reference_id ?? `dojah_${Date.now()}`,
    };
  }

  async lookupCac(type: 'BN' | 'RC', number: string): Promise<CacResult> {
    const q = new URLSearchParams({ rc_number: number, company_type: type === 'BN' ? 'BUSINESS_NAME' : 'COMPANY' }).toString();
    const basic = await this.call('GET', `/api/v1/kyc/cac/basic?${q}`);
    if (!basic?.entity?.company_name) return { found: false };
    const adv = await this.call('GET', `/api/v1/kyc/cac/advance?${q}`).catch(() => null);
    return {
      found: true, type, name: basic.entity.company_name, status: basic.entity.status ?? 'UNKNOWN',
      people: (adv?.entity?.affiliates ?? []).map((a: any) => ({ name: `${a.first_name ?? ''} ${a.last_name ?? ''}`.trim(), role: String(a.affiliate_type ?? '').toLowerCase() })),
    };
  }
}
