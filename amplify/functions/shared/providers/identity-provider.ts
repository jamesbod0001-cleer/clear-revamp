/**
 * Provider-agnostic identity verification. Pick a vendor later by setting IDENTITY_PROVIDER and
 * implementing one adapter below (Dojah, Prembly/IdentityPass, Smile ID, VerifyMe all expose
 * "NIN lookup + selfie face-match" and "CAC lookup" endpoints). 'mock' is for sandbox only.
 */
export interface NinResult {
  found: boolean;
  firstName?: string; lastName?: string; middleName?: string; dob?: string;
  faceMatch?: boolean;
  livenessPassed?: boolean;
  captureRejection?: 'MULTIPLE_FACES' | 'FACE_NOT_DETECTED' | 'LIVENESS_FAILED';
  faceMatchScore?: number;  // 0..1
  livenessScore?: number;   // 0..1
  nin?: string;            // authoritative NIN returned by a BVN provider; never a caller assertion
  ref?: string;
  /** The register's photo (base64 JPEG), from a plain lookup only. Saved to the vault for a reviewer, never logged. */
  photo?: string;
  /** The provider's own reason for a not-found answer, masked, for the logs only. */
  providerNote?: string;
  /** State of residence (or origin), from a plain lookup only, for the masked "Is this you?" preview. */
  state?: string;
}
export interface CacResult {
  found: boolean;
  name?: string; status?: string; type?: 'BN' | 'RC';
  people?: { name: string; role: string }[];
}
/** A BVN's record, for a guest's Tier 1 check: the phone numbers the bank holds, the name and date of birth. */
export interface BvnRecord {
  found: boolean;
  phones?: string[];
  firstName?: string; lastName?: string; dob?: string;
  middleName?: string; state?: string;
}
export interface IdentityProvider {
  name: string;
  /** BVN lookup without a selfie (Tier 1). Optional: a provider without it can't serve guest pay. */
  lookupBvn?(bvn: string): Promise<BvnRecord>;
  verifyNinWithSelfie(nin: string, selfieJpeg: Buffer): Promise<NinResult>;
  /** NIN register lookup without a selfie, to confirm a "not found" from the selfie check. Optional. */
  lookupNin?(nin: string): Promise<NinResult>;
  /** v6 · BVN (NIBSS) + selfie. Same result shape as NIN. */
  verifyBvnWithSelfie(bvn: string, selfieJpeg: Buffer): Promise<NinResult>;
  lookupCac(type: 'BN' | 'RC', number: string, includeAffiliates?: boolean): Promise<CacResult>;
  resolveAccountName?(accountNumber: string, bankCode: string): Promise<string | null>;
}

class MockIdentityProvider implements IdentityProvider {
  name = 'mock';
  async verifyNinWithSelfie(nin: string): Promise<NinResult> {
    if (nin.endsWith('0000')) return { found: false };
    return { found: true, firstName: 'TUNDE', lastName: 'BAKARE', dob: '1990-04-15', nin, faceMatchScore: nin.endsWith('9999') ? 0.4 : 0.93, livenessScore: 0.97, ref: `mock_${Date.now()}` };
  }
  async verifyBvnWithSelfie(bvn: string, selfie: Buffer): Promise<NinResult> { return this.verifyNinWithSelfie(bvn); }
  async lookupNin(nin: string): Promise<NinResult> {
    if (nin.endsWith('0000')) return { found: false };
    return { found: true, firstName: 'TUNDE', lastName: 'BAKARE', dob: '1990-04-15', nin, state: 'Lagos' };
  }
  async lookupBvn(bvn: string): Promise<BvnRecord> {
    if (bvn.endsWith('0000')) return { found: false };
    return { found: true, phones: ['08031234567'], firstName: 'TUNDE', lastName: 'BAKARE', dob: '1990-04-15', state: 'Lagos' };
  }
  async lookupCac(type: 'BN' | 'RC', number: string): Promise<CacResult> {
    if (number.endsWith('000')) return { found: false };
    return { found: true, type, name: type === 'BN' ? 'TUNDE’S GADGETS ENTERPRISES' : 'TUNDE GADGETS LIMITED', status: 'ACTIVE', people: [{ name: 'TUNDE BAKARE', role: type === 'BN' ? 'proprietor' : 'director' }] };
  }
}

/**
 * Template for a real vendor. Fill the two request builders + response mappers from the vendor's docs.
 * Keep all vendor-specific field names inside this class.
 */
class HttpIdentityProvider implements IdentityProvider {
  constructor(public name: string, private baseUrl: string, private apiKey: string, private appId?: string) {}
  private async post(path: string, body: unknown) {
    let res: Response;
    try {
      res = await fetch(`${this.baseUrl}${path}`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', Authorization: this.apiKey, ...(this.appId ? { AppId: this.appId } : {}) },
        body: JSON.stringify(body),
        // Selfie checks are slow; the callers run in 30-45 s Lambdas and still need to record the answer.
        signal: AbortSignal.timeout(15_000),
      });
    } catch (error) {
      const e = new Error(isTimeout(error) ? 'Identity provider did not answer in time' : 'Identity provider unreachable'); e.name = 'PROVIDER_ERROR'; throw e;
    }
    const json: any = await res.json().catch(() => ({}));
    if (!res.ok) { const e = new Error(json?.message ?? `HTTP ${res.status}`); e.name = 'PROVIDER_ERROR'; throw e; }
    return json;
  }
  async verifyNinWithSelfie(nin: string, selfieJpeg: Buffer): Promise<NinResult> {
    // TODO(vendor): set path + map fields.
    const r = await this.post(process.env.IDENTITY_NIN_PATH ?? '/nin/selfie', { nin, selfie_image: selfieJpeg.toString('base64') });
    const e = r.entity ?? r.data ?? r;
    return {
      found: !!(e.first_name ?? e.firstName),
      firstName: e.first_name ?? e.firstName, lastName: e.last_name ?? e.lastName ?? e.surname, middleName: e.middle_name,
      dob: e.date_of_birth ?? e.dob,
      faceMatchScore: normScore(e.selfie_verification?.confidence_value ?? e.face_match?.score),
      livenessScore: normScore(e.liveness?.score),
      ref: r.reference ?? r.id,
    };
  }
  async verifyBvnWithSelfie(bvn: string, selfieJpeg: Buffer): Promise<NinResult> {
    const r = await this.post(process.env.IDENTITY_BVN_PATH ?? '/bvn/selfie', { bvn, selfie_image: selfieJpeg.toString('base64') });
    const e = r.entity ?? r.data ?? r;
    return {
      found: !!(e.first_name ?? e.firstName), firstName: e.first_name ?? e.firstName, lastName: e.last_name ?? e.lastName, middleName: e.middle_name,
      dob: e.date_of_birth ?? e.dob, nin: e.nin, faceMatchScore: normScore(e.selfie_verification?.confidence_value ?? e.face_match?.score), livenessScore: normScore(e.liveness?.score), ref: r.reference ?? r.id,
    };
  }
  async lookupCac(type: 'BN' | 'RC', number: string): Promise<CacResult> {
    const r = await this.post(process.env.IDENTITY_CAC_PATH ?? '/cac', { rc_number: number, company_type: type });
    const e = r.entity ?? r.data ?? r;
    return {
      found: !!(e.company_name ?? e.name), type, name: e.company_name ?? e.name, status: e.status,
      people: (e.affiliates ?? e.directors ?? []).map((p: any) => ({ name: p.name ?? `${p.first_name} ${p.last_name}`, role: (p.type ?? p.role ?? '').toLowerCase() })),
    };
  }
}
const normScore = (v: unknown) => typeof v !== 'number' || !Number.isFinite(v) || v < 0 || v > 100 ? undefined : (v > 1 ? v / 100 : v);

import { GetSecretValueCommand, SecretsManagerClient } from '@aws-sdk/client-secrets-manager';
import { isTimeout } from '../fetch-timeout';
import { dojahConfiguration, DojahError, DojahIdentityProvider } from './dojah';

const secrets = new SecretsManagerClient({});
let dojahCredential: { value: string; expiresAt: number } | undefined;

async function dojahKey(secretId: string) {
  if (dojahCredential && dojahCredential.expiresAt > Date.now()) return dojahCredential.value;
  try {
    const r = await secrets.send(new GetSecretValueCommand({ SecretId: secretId }));
    const raw = r.SecretString ?? '';
    const value = raw.startsWith('{') ? JSON.parse(raw).DOJAH_SECRET_KEY : raw;
    if (typeof value !== 'string' || !value.trim()) throw new Error('Missing key');
    dojahCredential = { value: value.trim(), expiresAt: Date.now() + 60_000 };
    return dojahCredential.value;
  } catch {
    throw new DojahError(401);
  }
}

export async function getIdentityProvider(): Promise<IdentityProvider> {
  const name = process.env.IDENTITY_PROVIDER ?? 'mock';
  if (name === 'mock') {
    if (process.env.AMPLIFY_DATA_BUSINESS_ENV === 'prod') throw new Error('Mock identity provider is not allowed in prod');
    return new MockIdentityProvider();
  }
  if (name === 'dojah') {
    const config = dojahConfiguration();
    const secretId = process.env.DOJAH_SECRET_ID;
    if (!secretId && config.base === 'https://sandbox.dojah.io' && process.env.IDENTITY_SANDBOX !== 'true') throw new DojahError(401, 'sandbox_needs_DOJAH_SECRET_ID');
    return new DojahIdentityProvider(config.base, secretId ? await dojahKey(secretId) : config.key, config.appId);
  }
  // Any other name is the generic HTTP vendor. A mistyped name lands here too, so it must be fully configured.
  if (!process.env.IDENTITY_BASE_URL || !process.env.IDENTITY_API_KEY) throw new Error(`Identity provider "${name}" is not configured`);
  return new HttpIdentityProvider(name, process.env.IDENTITY_BASE_URL, process.env.IDENTITY_API_KEY, process.env.IDENTITY_APP_ID);
}
