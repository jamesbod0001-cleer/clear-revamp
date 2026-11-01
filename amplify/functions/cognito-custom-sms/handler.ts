import type { Handler } from 'aws-lambda';
import { buildClient, CommitmentPolicy, KmsKeyringNode } from '@aws-crypto/client-node';
import { Logger } from '@aws-lambda-powertools/logger';
import { SESv2Client, SendEmailCommand } from '@aws-sdk/client-sesv2';
import { SNSClient, PublishCommand } from '@aws-sdk/client-sns';
import { getMessaging } from '../shared/providers/messaging-provider';

const logger = new Logger({ serviceName: 'cognito-custom-sms' });
const { decrypt } = buildClient(CommitmentPolicy.REQUIRE_ENCRYPT_ALLOW_DECRYPT);
const keyring = new KmsKeyringNode({ keyIds: [process.env.KMS_KEY_ARN!] });

/**
 * F4 · Cognito CustomSMSSender trigger.
 *  - Nigerian numbers (+234) → SMS (Africa's Talking / Termii), as today.
 *  - Any other country, or custom:otp_channel = WHATSAPP → WhatsApp Business OTP template.
 *  - custom:otp_channel = EMAIL → nothing here; Cognito sends the email code (sign-up uses email as a verified attribute).
 * Never SMS abroad: international SMS is unreliable and expensive.
 *
 * OTP_DELIVERY=aws uses only AWS: email through SES when chosen or when the number is abroad,
 * otherwise SMS through SNS, falling back to whichever channel is left if the first one fails.
 */
export const handler: Handler = async (event) => {
  const attrs = event.request.userAttributes ?? {};
  const phone: string = attrs.phone_number ?? '';
  const channel: string = attrs['custom:otp_channel'] ?? (phone.startsWith('+234') ? 'SMS' : 'WHATSAPP');
  const aws = process.env.OTP_DELIVERY === 'aws';
  if (!aws && (channel === 'EMAIL' || !phone)) return event;

  const { plaintext } = await decrypt(keyring, Buffer.from(event.request.code, 'base64'));
  const code = plaintext.toString('utf8');
  const purpose = event.triggerSource === 'CustomSMSSender_ForgotPassword' ? 'reset your password' : 'verify your number';

  if (aws) {
    const text = `Your Cleer code is ${code}. Use it to ${purpose}. Never share it, not even with Cleer staff.`;
    await sendWithAws(phone, attrs.email ?? '', channel, code, text);
    return event;
  }

  try {
    if (channel === 'WHATSAPP') await sendWhatsAppOtp(phone, code);
    else await getMessaging().sendSms(phone, `Your Cleer code is ${code}. Use it to ${purpose}. Never share it, not even with Cleer staff.`);
  } catch (e: any) {
    logger.error('OTP send failed', { channel, e: e.message });
    throw e; // Cognito surfaces this to the client, which offers "Send by email instead"
  }
  return event;
};

async function sendWithAws(phone: string, email: string, channel: string, code: string, text: string) {
  const viaEmail = () => new SESv2Client({}).send(new SendEmailCommand({
    FromEmailAddress: process.env.OTP_EMAIL_FROM!,
    Destination: { ToAddresses: [email] },
    Content: { Simple: { Subject: { Data: `Your Cleer code: ${code}` }, Body: { Text: { Data: text } } } },
  }));
  const viaSms = () => new SNSClient({}).send(new PublishCommand({
    PhoneNumber: phone, Message: text,
    MessageAttributes: { 'AWS.SNS.SMS.SMSType': { DataType: 'String', StringValue: 'Transactional' } },
  }));
  const preferEmail = !!email && channel !== 'SMS';
  const order = [preferEmail ? viaEmail : viaSms, preferEmail ? (phone ? viaSms : null) : (email ? viaEmail : null)].filter(Boolean) as (() => Promise<unknown>)[];
  let last: any;
  for (const send of order) {
    try { await send(); return; } catch (e: any) { last = e; logger.error('OTP send failed', { name: e.name, e: e.message }); }
  }
  throw last ?? new Error('No phone or email to send the code to');
}

/** WhatsApp Business authentication template (e.g. Termii /api/whatsapp/send or Meta Cloud API). */
async function sendWhatsAppOtp(to: string, code: string) {
  const url = process.env.WHATSAPP_OTP_URL!;
  const res = await fetch(url, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${process.env.WHATSAPP_API_KEY}` },
    body: JSON.stringify({
      messaging_product: 'whatsapp', to: to.replace('+', ''), type: 'template',
      template: { name: process.env.WHATSAPP_OTP_TEMPLATE ?? 'cleer_otp', language: { code: 'en' },
        components: [{ type: 'body', parameters: [{ type: 'text', text: code }] }, { type: 'button', sub_type: 'url', index: '0', parameters: [{ type: 'text', text: code }] }] },
    }),
  });
  if (!res.ok) throw new Error(`WhatsApp OTP ${res.status}: ${await res.text().catch(() => '')}`);
}
