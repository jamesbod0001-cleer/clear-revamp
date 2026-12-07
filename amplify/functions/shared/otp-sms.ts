import { SNSClient, PublishCommand } from '@aws-sdk/client-sns';
import { sendTermiiSms, termiiSmsReady } from './termii-sms';
import { getMessaging } from './providers/messaging-provider';

/**
 * A security code by SMS, sent the same way as the sign-up codes (cognito-custom-sms): with OTP_DELIVERY=aws,
 * Nigerian numbers go through Termii first and AWS sends it if Termii fails; otherwise the messaging provider
 * (which, where its settings aren't given, is the log-only mock outside live and refuses in live).
 */
export async function sendCodeSms(phone: string, text: string, deps: {
  env?: Record<string, string | undefined>; termii?: typeof sendTermiiSms; sns?: (phone: string, text: string) => Promise<unknown>;
  messaging?: (phone: string, text: string) => Promise<unknown>; warn?: (reason: string) => void;
} = {}) {
  const env = deps.env ?? process.env;
  if (env.OTP_DELIVERY !== 'aws') { await (deps.messaging ?? ((p, t) => getMessaging().sendSms(p, t)))(phone, text); return; }
  if (termiiSmsReady(phone, env)) {
    try { await (deps.termii ?? sendTermiiSms)(phone, text, env); return; }
    catch (e: any) { (deps.warn ?? (r => console.warn('Termii SMS failed; sending through AWS', { reason: r })))(String(e?.message ?? e).slice(0, 60)); }
  }
  await (deps.sns ?? ((p, t) => new SNSClient({}).send(new PublishCommand({
    PhoneNumber: p, Message: t, MessageAttributes: { 'AWS.SNS.SMS.SMSType': { DataType: 'String', StringValue: 'Transactional' } },
  }))))(phone, text);
}
