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

const logger = new Logger({ serviceName: 'cognito-custom-sms' });
const { decrypt } = buildClient(CommitmentPolicy.REQUIRE_ENCRYPT_ALLOW_DECRYPT);
const keyring = new KmsKeyringNode({ keyIds: [process.env.KMS_KEY_ARN!] });

/** Cognito's CustomSMSSender verifies phone ownership by SMS or configured WhatsApp.
 * Email verification is a separate Cognito flow; failed SMS must never fall back to email.
 */
export const handler: Handler = async (event) => {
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
  const whatsapp = channel === 'WHATSAPP';
  if (whatsapp && !whatsappOtpReady()) throw new Error('WHATSAPP_NOT_READY');
  if (voice && !voiceOtpReady(phone)) throw new Error('VOICE_OTP_NOT_READY');
  // Every text path gets the same destination check, whichever provider sends it.
  if (!whatsapp) requireSmsDestination(phone);
  await requireOtpAllowance(phone);
  if (aws && !whatsapp && phone.startsWith('+1')) {
    const evidence = smsConsentEvidence(phone, event.userPoolId, event.request.clientMetadata);
    logger.info('SMS request consent declaration', { ...evidence, trigger: event.triggerSource });
  }

  const { plaintext } = await decrypt(keyring, Buffer.from(event.request.code, 'base64'));
  const code = plaintext.toString('utf8');
  const purpose = event.triggerSource === 'CustomSMSSender_ForgotPassword' ? 'reset your password' : 'verify your number';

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
