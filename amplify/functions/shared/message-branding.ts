/** Keep codes and transaction details in the body, never in subject/notification titles. */
export const verificationTemplate = {
  defaultEmailOption: 'CONFIRM_WITH_CODE',
  emailSubject: 'Cleer verification',
  emailMessage: '<h2>Cleer</h2><p>Use this code to complete your requested account action:</p><p style="font-size:28px;font-weight:bold;letter-spacing:4px">{####}</p><p>Enter it only in Cleer. Never share it, including with Cleer support. If you did not request this code, you can ignore this email.</p>',
  smsMessage: 'Cleer: Your verification code is {####}. Enter it only in Cleer. Cleer staff will never ask for this code.',
} as const;
export const brandedSubject = 'Cleer account update';
export function cleerFromAddress(configured: string): string {
  if (/[\r\n]/.test(configured)) throw new Error('INVALID_FROM_ADDRESS');
  const address = (configured.match(/<([^<>]+)>/)?.[1] ?? configured).trim();
  if (!/^[^\s<>@]+@[^\s<>@]+\.[^\s<>@]+$/.test(address)) throw new Error('INVALID_FROM_ADDRESS');
  return `Cleer <${address}>`;
}
export function cleerNotificationBody(heading: string, body: string): string {
  return `Cleer\n\n${heading}\n\n${body}\n\nOpen Cleer to view your update.`;
}
export function cleerSmsBody(body: string): string {
  return /^Cleer\b/i.test(body) ? body : `Cleer: ${body}`;
}
