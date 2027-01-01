import { timingSafeEqual } from 'node:crypto';
import { cleerSmsBody } from '../message-branding';
import type { Inbound, MessagingProvider } from './messaging-provider';
import { MESSAGING_TIMEOUT_MS } from '../fetch-timeout';

/**
 * Africa's Talking adapter — SMS, USSD and Voice from one vendor (Nigeria supported).
 *  SMS out:   POST {api}/version1/messaging (form: username,to,message[,from]) header apiKey
 *  Voice out: POST {voice}/call (form: username,from,to) — when answered, AT requests our voice callback (rider-gateway),
 *             which replies with XML <GetDigits> so the rider can press 1/2/3/4.
 *  USSD in:   POST form sessionId, serviceCode, phoneNumber, text → reply text/plain "CON …" / "END …"
 *  SMS in:    POST form from, to, text, date, id
 *  Voice in:  POST form sessionId, isActive, callerNumber/destinationNumber, dtmfDigits
 * AT can't sign callbacks: append ?secret=<MESSAGING_INBOUND_SECRET> to every callback URL you register.
 * Env: MESSAGING_PROVIDER=africastalking, MESSAGING_USERNAME, MESSAGING_SENDER_ID (alphanumeric/short code),
 *      MESSAGING_VOICE_NUMBER (+234… AT virtual number), secrets MESSAGING_API_KEY, MESSAGING_INBOUND_SECRET.
 *      Sandbox: MESSAGING_USERNAME=sandbox uses api.sandbox.africastalking.com.
 */
export class AfricasTalkingMessaging implements MessagingProvider {
  name = 'africastalking';
  constructor(private username: string, private apiKey: string, private senderId?: string, private voiceNumber?: string) {}
  private get api() { return this.username === 'sandbox' ? 'https://api.sandbox.africastalking.com' : 'https://api.africastalking.com'; }
  private get voice() { return this.username === 'sandbox' ? 'https://voice.sandbox.africastalking.com' : 'https://voice.africastalking.com'; }

  private async form(url: string, fields: Record<string, string | undefined>) {
    const body = new URLSearchParams(Object.entries(fields).filter(([, v]) => v != null) as [string, string][]);
    const res = await fetch(url, { method: 'POST', headers: { apiKey: this.apiKey, Accept: 'application/json', 'Content-Type': 'application/x-www-form-urlencoded' }, body, signal: AbortSignal.timeout(MESSAGING_TIMEOUT_MS) });
    if (!res.ok) throw new Error(`Africa's Talking ${res.status}: ${await res.text()}`);
    return res.json().catch(() => ({}));
  }

  async sendSms(to: string, message: string) {
    message = cleerSmsBody(message);
    const r: any = await this.form(`${this.api}/version1/messaging`, { username: this.username, to, message, from: this.senderId });
    const st = r?.SMSMessageData?.Recipients?.[0]?.status;
    if (st && !/success/i.test(st)) throw new Error(`SMS not sent: ${st}`);
  }

  async callWithMessage(to: string, _tts: string) {
    if (!this.voiceNumber) throw new Error('MESSAGING_VOICE_NUMBER not set');
    // The spoken menu is served by rider-gateway when AT fetches the callback for this call.
    const r: any = await this.form(`${this.voice}/call`, { username: this.username, from: this.voiceNumber, to });
    const st = r?.entries?.[0]?.status, err = r?.errorMessage;
    if ((err && err !== 'None') || (st && !/queued|success/i.test(st))) throw new Error(`Call not placed: ${st ?? err}`);
  }

  verifyInbound(headers: Record<string, string | undefined>, _raw: string, query?: Record<string, string | undefined>) {
    const secret = process.env.MESSAGING_INBOUND_SECRET;
    return !!secret && (same(query?.secret, secret) || same(headers['x-cleer-inbound-secret'], secret));
  }

  parseInbound(_ct: string, raw: string): Inbound {
    const p = Object.fromEntries(new URLSearchParams(raw));
    const e164 = (n?: string) => !n ? '' : n.startsWith('+') ? n : n.startsWith('0') ? `+234${n.slice(1)}` : `+${n}`;
    if (p.serviceCode !== undefined) return { channel: 'USSD', phone: e164(p.phoneNumber), text: p.text ?? '', sessionId: p.sessionId };
    if (p.isActive !== undefined || p.dtmfDigits !== undefined) {
      // Outbound call → the rider is destinationNumber; inbound call → callerNumber.
      const phone = p.direction === 'Outbound' ? p.destinationNumber : p.callerNumber;
      return { channel: 'VOICE', phone: e164(phone ?? p.callerNumber), text: p.dtmfDigits ?? '', sessionId: p.sessionId };
    }
    return { channel: 'SMS', phone: e164(p.from), text: (p.text ?? '').trim() };
  }

  ussdReply(text: string, end: boolean) {
    return { statusCode: 200, headers: { 'Content-Type': 'text/plain' }, body: `${end ? 'END' : 'CON'} ${text}` };
  }

  voiceMenu(prompt: string, callbackUrl: string) {
    const xml = `<?xml version="1.0" encoding="UTF-8"?><Response><GetDigits timeout="20" finishOnKey="#" callbackUrl="${esc(callbackUrl)}"><Say>${esc(prompt)}</Say></GetDigits><Say>We did not get your input. Goodbye.</Say></Response>`;
    return { statusCode: 200, headers: { 'Content-Type': 'application/xml' }, body: xml };
  }
  /**
   * A deal call (shared/deal-call.ts): say [say], then connect the person who answered to [to], recorded. The other
   * person sees Cleer's voice number, never the caller's.
   */
  voiceDial(say: string, to: string) {
    const callerId = this.voiceNumber ? ` callerId="${esc(this.voiceNumber)}"` : '';
    const xml = `<?xml version="1.0" encoding="UTF-8"?><Response><Say>${esc(say)}</Say><Dial phoneNumbers="${esc(to)}" record="true" sequential="true"${callerId}/></Response>`;
    return { statusCode: 200, headers: { 'Content-Type': 'application/xml' }, body: xml };
  }
  voiceSay(text: string) {
    return { statusCode: 200, headers: { 'Content-Type': 'application/xml' }, body: `<?xml version="1.0" encoding="UTF-8"?><Response><Say>${esc(text)}</Say></Response>` };
  }
}
const same = (a: string | undefined, b: string) => { const x = Buffer.from(String(a ?? '')), y = Buffer.from(b); return x.length === y.length && timingSafeEqual(x, y); };
const esc = (s: string) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
