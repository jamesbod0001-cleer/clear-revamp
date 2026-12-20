/** Cleer is the intermediary, not a marketplace. These phrases start a draft
 * for an already agreed sale with one buyer, or open the caller's own deals.
 * They never search another vendor's catalogue or invoke a financial action.
 */
export function sellerOrderRequest(text: string): boolean {
  const t = text.normalize('NFKC').trim();
  return t.length <= 600 && /^(?:(?:hi|hey|hello)\s*[,!]\s*)?(?:i\s+(?:(?:just|don)\s+)?(?:sold|sell)|i(?:'ve| have)\s+(?:just\s+)?sold|customer\s+(?:just\s+)?(?:bought|buy)|(?:create|start|make)\s+(?:a\s+)?(?:new\s+)?(?:sale|seller\s+deal|order|payment\s+link)\s+for|new\s+(?:sale|order)\s*:)(?:\s|$)/i.test(t);
}

/** Exact read-only shortcuts; never interpret "release", "refund" or
 * "cancel" as permission to move money. Existing role checks still apply. */
export function transactionMenuRequest(text: string): string | undefined {
  const t = text.normalize('NFKC').toLowerCase().trim().replace(/[?.!]+$/, '').trim();
  if (/^(?:my (?:deals|sales|orders)|(?:show|check) my (?:deals|sales|orders)|(?:check|track) (?:my )?(?:order|delivery)|where is my (?:order|delivery)|has my buyer paid|buyer don pay|payment status|order status|deal status)$/.test(t)) return 'wa_deals';
  if (/^(?:my receipts|show my receipts|get my receipt)$/.test(t)) return 'wa_pick:receipt';
  if (/^(?:i want to pay|how do i pay|pay my deal)$/.test(t)) return 'wa_pick:pay';
  return undefined;
}
