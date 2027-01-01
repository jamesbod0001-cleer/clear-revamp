import { sendWhatsAppOtp, whatsappOtpReady } from '../shared/whatsapp-provider';
import { smsConsentEvidence } from '../shared/sms-consent';
import type { Handler } from 'aws-lambda';
import { buildClient, CommitmentPolicy, KmsKeyringNode } from '@aws-crypto/client-node';
import { Logger } from '@aws-lambda-powertools/logger';
import { requireSmsDestination } from '../shared/otp-routing';
import { SNSClient, PublishCommand } from '@aws-sdk/client-sns';
import { getMessaging } from '../shared/providers/messaging-provider';
import { sendTermiiSms, termiiSmsReady } from '../shared/termii-sms';
import { requireOtpAllowance } from '../shared/otp-send-limits';
import { sendTermiiVoiceOtp, voiceOtpReady } from '../shared/termii-voice';
import { SESv2Client, SendEmailCommand } from '@aws-sdk/client-sesv2';
import { abroadCodesOn, codeEmail, codeMayGoToEmail } from '../shared/account-preferences';
import { cleerFromAddress } from '../shared/message-branding';
import { CognitoIdentityProviderClient } from '@aws-sdk/client-cognito-identity-provider';
import { refuseNumberMove } from '../shared/number-guard';
import { LINE_REFUSAL_TEXT, lineLookupOn, lookupLineRefusal, refuseNonMobile } from '../shared/phone-line-check';
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DynamoDBDocumentClient } from '@aws-sdk/lib-dynamodb';
import { emailChangeRequest, emailChangeRequestText, requirePhoneChangeApproval } from '../shared/contact-change';

const logger = new Logger({ serviceName: 'cognito-custom-sms' });
const { decrypt } = buildClient(CommitmentPolicy.REQUIRE_ENCRYPT_ALLOW_DECRYPT);
const keyring = new KmsKeyringNode({ keyIds: [process.env.KMS_KEY_ARN!] });
const cognito = new CognitoIdentityProviderClient({});
const db = DynamoDBDocumentClient.from(new DynamoDBClient({}));
/** The codes that, once typed in, make this number the account's verified sign-in. */
const PROVES_NUMBER = new Set(['CustomSMSSender_SignUp', 'CustomSMSSender_ResendCode', 'CustomSMSSender_VerifyUserAttribute',
  'CustomSMSSender_UpdateUserAttribute', 'CustomSMSSender_AdminCreateUser']);

/** Cognito's CustomSMSSender verifies phone ownership by SMS or configured WhatsApp.
 * Email verification is a separate Cognito flow; failed SMS must never fall back to email.
 */
export const handler: Handler = async (event) => {
  // The same function is Cognito's message trigger, so an email change is told to the old number and old email the
  // moment it is asked for. Cognito's own message is left as it is, and nothing here ever stops it.
  if (String(event.triggerSource ?? '').startsWith('CustomMessage_')) { await alertEmailChange(event); return event; }
  const attrs = event.request.userAttributes ?? {};
  const phone: string = attrs.phone_number ?? '';
  // EMAIL marks how the account signed up (email-signup sets it). This trigger only ever delivers to the phone,
  // so a later phone verification for those accounts goes by SMS rather than failing forever.
  // Gap 12: the code screen's "Send via WhatsApp" asks for this one resend to go by WhatsApp.
  // It still goes to the account's own phone number, so it proves the same ownership.
  const resendTo = event.triggerSource === 'CustomSMSSender_ResendCode' ? event.request.clientMetadata?.otpChannel : undefined;
  // "Call me and read it out" on the code screen: this one resend is spoken on a call to the same number.
  const voice = resendTo === 'VOICE';
  const channel: string = voice ? 'VOICE' : resendTo === 'WHATSAPP' || attrs['custom:otp_channel'] === 'WHATSAPP' ? 'WHATSAPP' : 'SMS';
  const aws = process.env.OTP_DELIVERY === 'aws';
  if (!phone) throw new Error('SMS_DESTINATION_INVALID');
  // A code that would prove this number for an account (sign-up, or adding it to a signed-in account) is never sent
  // while another account that is in use signs in with it: confirming it would move the number off that account
  // (shared/number-guard.ts). Sign-in and reset codes go to the account's own number and move nothing.
  const proves = PROVES_NUMBER.has(event.triggerSource);
  if (proves) {
    // Only a SIM-card mobile gets a code that proves a number: not a landline, VoIP or "virtual" number, nor one that
    // isn't a real number at all (shared/phone-line-check.ts). Checked first: it is free and needs nobody.
    refuseNonMobile(phone);
    await refuseNumberMove(cognito, event.userPoolId, phone, { sub: attrs.sub, email: attrs.email });
    // A code to a number the account doesn't already have needs the owner's password first (shared/contact-change.ts),
    // so a stolen sign-in can't move the account, and its password resets, to another phone.
    await requirePhoneChangeApproval(event, phone, { cognito, table: process.env.OTP_LIMIT_TABLE });
  }
  const whatsapp = channel === 'WHATSAPP';
  if (whatsapp && !whatsappOtpReady()) throw new Error('WHATSAPP_NOT_READY');
  if (voice && !voiceOtpReady(phone)) throw new Error('VOICE_OTP_NOT_READY');
  // Every text path gets the same destination check, whichever provider sends it.
  if (!whatsapp) requireSmsDestination(phone);
  // Reset codes are counted apart from sign-in and verification codes (shared/otp-send-limits.ts).
  await requireOtpAllowance(phone, process.env, undefined, event.triggerSource);
  // Termii's live check of what the line really is (off until TERMII_LOOKUP_ENABLED=true). After the allowance, so the
  // same limits that cap texts cap paid checks too; a number it can't check still gets its code.
  if (proves && lineLookupOn()) {
    const refusal = await lookupLineRefusal(phone, { store: db, table: process.env.OTP_LIMIT_TABLE, log: (msg, info) => logger.warn(msg, info) });
    if (refusal) throw new Error(`${refusal}: ${LINE_REFUSAL_TEXT[refusal]}`);
  }
  if (aws && !whatsapp && phone.startsWith('+1')) {
    const evidence = smsConsentEvidence(phone, event.userPoolId, event.request.clientMetadata);
    logger.info('SMS request consent declaration', { ...evidence, trigger: event.triggerSource });
  }

  const { plaintext } = await decrypt(keyring, Buffer.from(event.request.code, 'base64'));
  const code = plaintext.toString('utf8');
  const purpose = event.triggerSource === 'CustomSMSSender_ForgotPassword' ? 'reset your password'
    : event.request.clientMetadata?.purpose === 'PASSWORD_CHANGE' ? 'confirm your password change' : 'verify your number';
  // "Codes when abroad": a copy to the verified email as well, for the person who turned it on. Sent beside the text,
  // never instead of it, and never for a code that proves a number (account-preferences.ts). A failed copy is logged.
  await copyToEmail(event, attrs, code, purpose);

  if (whatsapp) { await sendWhatsAppOtp(phone, code); return event; }
  if (voice) {
    // No fallback to a text: the person asked for a call because texts are not reaching them.
    try { await sendTermiiVoiceOtp(phone, code); }
    catch (e: any) { logger.error('OTP call failed', { channel, e: String(e?.message ?? e).slice(0, 60) }); throw e; }
    return event;
  }
  if (aws) {
    const text = `Cleer: Your code is ${code}. Use it to ${purpose}. Never share it, not even with Cleer staff.`;
    await sendWithAws(phone, text);
    return event;
  }

  try {
    await getMessaging().sendSms(phone, `Cleer: Your code is ${code}. Use it to ${purpose}. Never share it, not even with Cleer staff.`);
  } catch (e: any) {
    logger.error('OTP send failed', { channel, e: e.message });
    throw e; // Surface delivery failure without cross-channel verification.
  }
  return event;
};

async function copyToEmail(event: any, attrs: Record<string, string | undefined>, code: string, purpose: string) {
  const from = process.env.OTP_EMAIL_FROM;
  if (!from || !codeMayGoToEmail(event.triggerSource, attrs)) return;
  try {
    // The account security table is the send-limit table here. The copy goes only to the email that was verified when
    // the setting was turned on, never to one a stolen sign-in put on the account since.
    if (!(await abroadCodesOn(attrs.sub!, undefined, process.env.OTP_LIMIT_TABLE, attrs.email))) return;
    const mail = codeEmail(code, purpose);
    await new SESv2Client({}).send(new SendEmailCommand({ FromEmailAddress: cleerFromAddress(from), Destination: { ToAddresses: [attrs.email!] },
      Content: { Simple: { Subject: { Data: mail.subject, Charset: 'UTF-8' }, Body: { Text: { Data: mail.text, Charset: 'UTF-8' } } } } }));
  } catch (e: any) {
    logger.warn('Code email copy failed', { reason: String(e?.name ?? e?.message ?? e).slice(0, 60) });
  }
}

async function alertEmailChange(event: any) {
  try {
    const change = await emailChangeRequest(event, cognito);
    if (!change) return;
    const { heading, body } = emailChangeRequestText(change.newEmail);
    logger.info('Email change requested; old contacts told', { phone: !!change.oldPhone, email: !!change.oldEmail });
    const from = process.env.OTP_EMAIL_FROM;
    await Promise.all([
      change.oldPhone ? sendText(change.oldPhone, `Cleer: ${body}`).catch((e: any) => logger.warn('Email change text failed', { reason: String(e?.message ?? e).slice(0, 60) })) : null,
      change.oldEmail && from ? new SESv2Client({}).send(new SendEmailCommand({ FromEmailAddress: cleerFromAddress(from), Destination: { ToAddresses: [change.oldEmail] },
        Content: { Simple: { Subject: { Data: heading, Charset: 'UTF-8' }, Body: { Text: { Data: `${body}\n\nThis message went to the email your account has now.`, Charset: 'UTF-8' } } } } }))
        .catch((e: any) => logger.warn('Email change email failed', { reason: String(e?.name ?? e).slice(0, 60) })) : null,
    ]);
  } catch (e: any) {
    logger.warn('Email change alert failed', { reason: String(e?.name ?? e?.message ?? e).slice(0, 60) });
  }
}

/** A plain text to the account's own number, by the same route as the codes. */
async function sendText(phone: string, text: string) {
  if (process.env.OTP_DELIVERY === 'aws') return sendWithAws(phone, text);
  await getMessaging().sendSms(phone, text);
}

async function sendWithAws(phone: string, text: string) {
  // Nigerian numbers go through Termii, which costs a fraction of AWS's rate there. If Termii fails, AWS still
  // sends the code. A Termii timeout can mean the code arrives twice, but it is the same code either way.
  if (termiiSmsReady(phone)) {
    try { await sendTermiiSms(phone, text); return; }
    catch (e: any) { logger.warn('Termii SMS failed; sending through AWS', { reason: String(e?.message ?? e).slice(0, 60) }); }
  }
  // No cross-channel fallback: Cognito marks phone_number_verified after this code is confirmed.
  await new SNSClient({}).send(new PublishCommand({
    PhoneNumber: phone, Message: text,
    MessageAttributes: { 'AWS.SNS.SMS.SMSType': { DataType: 'String', StringValue: 'Transactional' } },
  }));
}
