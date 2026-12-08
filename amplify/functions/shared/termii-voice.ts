/**
 * A sign-in code read out on a phone call, through Termii's voice call API (developer.termii.com/voice-call).
 * For a person whose texts are not arriving: the call goes to the same number the text would, so it proves the
 * same ownership. Termii reads the digits in English and takes no language setting.
 */
type Env = Record<string, string | undefined>;

/** Calls go to Nigerian mobile numbers only, and only where a deployment has switched them on. */
export function voiceOtpReady(to: string, source: Env = process.env) {
  return source.VOICE_OTP_ENABLED === 'true' && /^\+234[1-9]\d{9}$/.test(to);
}

/** Whether this deployment offers the call at all; the app shows "Call me" from this. */
export const voiceOtpEnabled = (source: Env = process.env) => source.VOICE_OTP_ENABLED === 'true';

export async function sendTermiiVoiceOtp(to: string, code: string, source: Env = process.env, request: typeof fetch = fetch) {
  let base: URL;
  try { base = new URL(source.TERMII_SMS_BASE_URL ?? ''); } catch { throw new Error('VOICE_OTP_NOT_READY'); }
  // The key travels in the body, so it only ever goes to a termii.com host.
  if (base.protocol !== 'https:' || !/^(?:[a-z0-9-]+\.)*termii\.com$/.test(base.hostname) || base.port ||
      base.username || base.password || base.search || base.hash || !/^\/?$/.test(base.pathname)) throw new Error('VOICE_OTP_NOT_READY');
  const key = source.TERMII_API_KEY?.trim();
  if (!key || /\s/.test(key)) throw new Error('VOICE_OTP_NOT_READY');
  // Termii reads codes of 4 to 8 digits. Cognito's are 6.
  if (!voiceOtpReady(to, source) || !/^\d{4,8}$/.test(code)) throw new Error('VOICE_OTP_INVALID');
  let response: Response;
  try {
    response = await request(`${base.origin}/api/sms/otp/call`, {
      method: 'POST', redirect: 'error', signal: AbortSignal.timeout(8000), headers: { 'Content-Type': 'application/json' },
      // Sent as a number, as Termii's reference shows. A code with a leading zero cannot be a number, so it goes as text.
      body: JSON.stringify({ api_key: key, phone_number: to.slice(1), code: code.startsWith('0') ? code : Number(code) }),
    });
  } catch { throw new Error('VOICE_OTP_UNCONFIRMED'); } // Do not call twice: a timeout can come after the call was placed.
  if (!response.ok) throw new Error(`VOICE_OTP_REJECTED_${response.status}`);
  const result: any = await response.json().catch(() => null);
  const id = result?.pinId ?? result?.message_id_str ?? result?.message_id;
  if (result?.code !== 'ok' || (typeof id !== 'string' && typeof id !== 'number') || !String(id).trim()) throw new Error('VOICE_OTP_UNCONFIRMED');
  return { callId: String(id) }; // Accepted by Termii, not proof the phone rang.
}
