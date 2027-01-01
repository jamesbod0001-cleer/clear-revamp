import { cleerSmsBody } from '../message-branding';
import { timingSafeEqual } from 'node:crypto';
import { MESSAGING_TIMEOUT_MS } from '../fetch-timeout';

const safeEqual = (a: string | undefined, b: string) => { const x = Buffer.from(String(a ?? '')), y = Buffer.from(b); return x.length === y.length && timingSafeEqual(x, y); };

/**
 * Provider-agnostic SMS / USSD / voice for riders on basic phones (Termii, Africa's Talking, Twilio…).
 * Outbound: sendSms + callWithOtp. Inbound: parseInbound normalises USSD sessions, SMS replies and IVR digits.
 */
export interface Inbound {
  channel: 'USSD' | 'SMS' | 'VOICE';
  phone: string;           // E.164
  text: string;            // USSD: full "*" joined input so far ("1*ABC123*482913"); SMS: body; VOICE: DTMF digits
  sessionId?: string;
}
export interface MessagingProvider {
  name: string;
  sendSms(to: string, body: string): Promise<void>;
  callWithMessage(to: string, ttsText: string): Promise<void>;
  verifyInbound(headers: Record<string, string | undefined>, rawBody: string, query?: Record<string, string | undefined>): boolean;
  parseInbound(contentType: string, rawBody: string): Inbound;
  /** Format a USSD reply. end=true closes the session. */
  ussdReply(text: string, end: boolean): { statusCode: number; headers: Record<string, string>; body: string };
  /** Voice IVR responses (optional — providers without IVR fall back to SMS). */
  voiceMenu?(prompt: string, callbackUrl: string): { statusCode: number; headers: Record<string, string>; body: string };
  voiceSay?(text: string): { statusCode: number; headers: Record<string, string>; body: string };
  /** Say [say], then connect the answered call to [to], recorded (deal calls). Only providers that can bridge a call. */
  voiceDial?(say: string, to: string): { statusCode: number; headers: Record<string, string>; body: string };
}

const toE164 = (p: string) => p.startsWith('+') ? p : p.startsWith('0') ? `+234${p.slice(1)}` : `+${p}`;

/** The mock writes message text (codes included) to the log and sends nothing: never acceptable with live money. */
const mockOnlyOutsideLive = () => { if (process.env.AMPLIFY_DATA_BUSINESS_ENV === 'prod') throw new Error('MESSAGING_NOT_CONFIGURED'); };

/** Africa's Talking-style form payloads (sessionId, phoneNumber, text). Works as a template for others. */
class FormMessaging implements MessagingProvider {
  constructor(public name: string, private apiKey: string, private username: string, private senderId: string) {}
  async sendSms(to: string, body: string) {
    body = cleerSmsBody(body);
    if (this.name === 'mock') { mockOnlyOutsideLive(); console.log('[SMS mock]', to, body); return; }
    // Generic JSON vendor: used for any MESSAGING_PROVIDER name without its own class. A mistyped name lands here
    // too, so with no endpoint set it fails with a clear reason instead of posting to nowhere.
    if (!process.env.MESSAGING_SMS_URL) throw new Error('MESSAGING_NOT_CONFIGURED');
    const res = await fetch(process.env.MESSAGING_SMS_URL, {
      method: 'POST', headers: { 'Content-Type': 'application/json', apiKey: this.apiKey },
      body: JSON.stringify({ username: this.username, to, from: this.senderId, message: body, sms: body, api_key: this.apiKey }),
      signal: AbortSignal.timeout(MESSAGING_TIMEOUT_MS),
    });
    if (!res.ok) throw new Error(`SMS failed ${res.status}`);
  }
  async callWithMessage(to: string, tts: string) {
    if (this.name === 'mock') { mockOnlyOutsideLive(); console.log('[VOICE mock]', to, tts); return; }
    if (!process.env.MESSAGING_VOICE_URL) throw new Error('MESSAGING_NOT_CONFIGURED');
    const res = await fetch(process.env.MESSAGING_VOICE_URL, { method: 'POST', headers: { 'Content-Type': 'application/json', apiKey: this.apiKey }, body: JSON.stringify({ to, text: tts, api_key: this.apiKey }), signal: AbortSignal.timeout(MESSAGING_TIMEOUT_MS) });
    if (!res.ok) throw new Error(`Voice failed ${res.status}`);
  }
  verifyInbound(h: Record<string, string | undefined>, _raw?: string, q?: Record<string, string | undefined>) {
    const secret = process.env.MESSAGING_INBOUND_SECRET;
    if (this.name === 'mock' && process.env.AMPLIFY_DATA_BUSINESS_ENV !== 'prod' && !secret) return true;
    return !!secret && (safeEqual(h['x-cleer-inbound-secret'], secret) || safeEqual(q?.secret, secret)); // set this as a custom header / query param in the vendor console
  }
  parseInbound(contentType: string, raw: string): Inbound {
    const p: Record<string, string> = contentType.includes('json') ? JSON.parse(raw) : Object.fromEntries(new URLSearchParams(raw));
    if (p.sessionId && p.serviceCode !== undefined) return { channel: 'USSD', phone: toE164(p.phoneNumber), text: p.text ?? '', sessionId: p.sessionId };
    if (p.dtmfDigits !== undefined) return { channel: 'VOICE', phone: toE164(p.callerNumber ?? p.phoneNumber), text: p.dtmfDigits, sessionId: p.sessionId };
    return { channel: 'SMS', phone: toE164(p.from ?? p.sender ?? p.phoneNumber), text: (p.text ?? p.message ?? '').trim() };
  }
  ussdReply(text: string, end: boolean) {
    return { statusCode: 200, headers: { 'Content-Type': 'text/plain' }, body: `${end ? 'END' : 'CON'} ${text}` };
  }
}

import { AfricasTalkingMessaging } from './africastalking';
import { sendTermiiSms } from '../termii-sms';

/**
 * Texts through Termii's DND route, the same sender as the sign-up codes (shared/termii-sms.ts), so its guards hold:
 * Nigerian numbers only, at most 918 characters, and the key only ever goes to a termii.com host.
 * Termii can't do the rest: a text from "Cleer" can't be replied to, and its voice API only reads out a number code.
 * So with MESSAGING_VOICE_PROVIDER=africastalking, calls, USSD and replies (to a short code) go through Africa's
 * Talking, while texts stay on Termii. Without it, a call fails and inbound uses the generic shared-secret check.
 */
class TermiiMessaging extends FormMessaging {
  private other = process.env.MESSAGING_VOICE_PROVIDER === 'africastalking'
    ? new AfricasTalkingMessaging(process.env.MESSAGING_USERNAME ?? '', process.env.MESSAGING_API_KEY ?? '', undefined, process.env.MESSAGING_VOICE_NUMBER)
    : null;
  constructor() { super('termii', '', '', 'Cleer'); }
  async sendSms(to: string, body: string) { await sendTermiiSms(to, cleerSmsBody(body)); }
  async callWithMessage(to: string, tts: string) {
    if (!this.other) throw new Error('MESSAGING_NOT_CONFIGURED');
    await this.other.callWithMessage(to, tts);
  }
  verifyInbound(h: Record<string, string | undefined>, raw: string, q?: Record<string, string | undefined>) {
    return this.other ? this.other.verifyInbound(h, raw, q) : super.verifyInbound(h, raw, q);
  }
  parseInbound(contentType: string, raw: string): Inbound {
    return this.other ? this.other.parseInbound(contentType, raw) : super.parseInbound(contentType, raw);
  }
  ussdReply(text: string, end: boolean) { return this.other ? this.other.ussdReply(text, end) : super.ussdReply(text, end); }
  get voiceMenu() { return this.other ? this.other.voiceMenu.bind(this.other) : undefined; }
  get voiceSay() { return this.other ? this.other.voiceSay.bind(this.other) : undefined; }
  get voiceDial() { return this.other ? this.other.voiceDial.bind(this.other) : undefined; }
}

/** Whether a call can be placed at all: Termii alone can't speak words (see TermiiMessaging). */
export const callsReady = () => process.env.MESSAGING_PROVIDER !== 'termii' || process.env.MESSAGING_VOICE_PROVIDER === 'africastalking';

export function getMessaging(): MessagingProvider {
  const name = process.env.MESSAGING_PROVIDER ?? 'mock';
  if (name === 'mock' && process.env.AMPLIFY_DATA_BUSINESS_ENV === 'prod') throw new Error('Mock messaging is not allowed in prod');
  if (name === 'termii') return new TermiiMessaging();
  if (name === 'africastalking') return new AfricasTalkingMessaging(process.env.MESSAGING_USERNAME!, process.env.MESSAGING_API_KEY!, process.env.MESSAGING_SENDER_ID, process.env.MESSAGING_VOICE_NUMBER);
  return new FormMessaging(name, process.env.MESSAGING_API_KEY ?? '', process.env.MESSAGING_USERNAME ?? '', process.env.MESSAGING_SENDER_ID ?? 'Cleer');
}
