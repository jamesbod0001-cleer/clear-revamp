/** What the agreement chat scanner looks for. Kept apart from the stream handler so the rules can be tested. */
export type ChatFlag = 'ACCOUNT_NUMBER' | 'PAY_DIRECT' | 'PHONE_NUMBER' | 'EXTERNAL_LINK';

const WALLETS = 'palmpay|moniepoint|kuda';
const RULES: [ChatFlag, RegExp][] = [
  ['ACCOUNT_NUMBER', /\b\d{10}\b/],
  // "Send it directly to my house" is about delivery; only money moved around Cleer counts. OPay is a way to pay inside Cleer,
  // so it only counts when someone points at their own OPay account.
  ['PAY_DIRECT', new RegExp([
    String.raw`\b(pay|transfer)\b.{0,25}\b(direct(ly)?|outside)\b`,
    String.raw`\bsend\b.{0,25}(\b(money|payment|cash|funds|naira|balance)\b|₦).{0,25}\b(direct(ly)?|outside)\b`,
    String.raw`\b(pay|send|transfer)\b.{0,25}\b(my account|${WALLETS})\b`,
    String.raw`\b(my|your) opay\b|\bopay (account|number|wallet)\b`,
    String.raw`\b(outside|off)\s+cleer\b`,
  ].join('|'), 'i')],
  ['PHONE_NUMBER', /(\+?234|0)[789][01]\d{8}\b/],
  // A Cleer link is the Cleer host (optionally a port) and then a path, a space or the end. Anything else after the
  // host, such as "@evil.com" (which makes the Cleer name a username) or ".evil.io", is an outside link.
  ['EXTERNAL_LINK', /https?:\/\/(?!([a-z0-9-]+\.)*(cleer\.ng|cleerpayments\.com)(:\d{1,5})?(?=[/?#\s]|[.,;:!)\]'"]*(\s|$)))/i],
];
const BANK_CONTEXT = new RegExp(String.raw`\b(account|acct|a\/c|bank|transfer|pay|send|gtb|gtbank|uba|zenith|access|fidelity|first bank|opay|${WALLETS})\b`, 'i');

export const CHAT_WARNINGS: Record<ChatFlag, string> = {
  ACCOUNT_NUMBER: 'This message contains what looks like a bank account number. Never pay outside Cleer — your money is only protected in escrow.',
  PAY_DIRECT: 'Someone suggested paying outside Cleer. Payments made outside Cleer are not protected and can’t be refunded.',
  PHONE_NUMBER: 'Keep the conversation here so it can be used as evidence if something goes wrong.',
  EXTERNAL_LINK: 'Be careful with links. Cleer will never ask you to pay or log in on another website.',
};

/** The first rule a chat message trips, and whether it is serious enough for staff to review. */
export function scanChatMessage(body: string): { flag: ChatFlag; review: boolean } | null {
  const hits = RULES.filter(([, re]) => re.test(body)).map(([flag]) => flag);
  if (!hits.length) return null;
  // Staff see every request to pay outside Cleer, whichever rule gives the chat its warning. A bare ten-digit number is
  // as likely an order or tracking number, so on its own it only reaches staff next to bank or payment words.
  return { flag: hits[0], review: hits.includes('PAY_DIRECT') || (hits.includes('ACCOUNT_NUMBER') && BANK_CONTEXT.test(body)) };
}
