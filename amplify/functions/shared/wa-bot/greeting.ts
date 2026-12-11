/**
 * What counts as "hello" in the Cleer WhatsApp chat. People greet in many ways ("Hi Cleer", "Hello 👋", "Good day o",
 * "Heyyy", "How far"), and every one of them must get the menu, never silence or "we didn't understand".
 *
 * Two levels:
 * - `isMenuWord`: the short, exact words that always mean "show me the menu". Safe to honour in the middle of a flow,
 *   where the person may be typing an answer (a name, an item).
 * - `isGreeting`: the wide net, used when the person is not in the middle of answering a question.
 */
const MENU_WORDS = /^(menu|hi|hello|hey|start|home|send funds|good (morning|afternoon|evening))[.! ]*$/i;
export const isMenuWord = (text: string) => MENU_WORDS.test(text.trim());

const HELLO = '(?:menu|start|home|send funds|h+i+|h+e+y+|h+e+l+o+|hallo|hullo|hiya|howdy|greetings|good (?:morning|afternoon|evening|day|night)|morning|afternoon|evening|how far|how are you|how you dey|wetin dey|sannu|ndewo|bawo ni|e kaaro|e kaasan|e ku irole)';
const ONLY_HELLOS = new RegExp(`^${HELLO}(?: ${HELLO})*$`);
/** Words people add to a greeting that carry no request: who they are greeting, or politeness. */
const FILLER = /\b(?:cleer|clear|cleerpayments|team|there|please|pls|sir|ma|madam|boss|everyone|all|admin|support|o+|oo+h?)\b/g;

export function isGreeting(text: string): boolean {
  if (isMenuWord(text)) return true;
  const said = text.toLowerCase().normalize('NFKC')
    .replace(/[^\p{L}\p{N}\s]/gu, ' ') // emoji and punctuation: "Hi 👋!!" is "hi"
    .replace(/\s+/g, ' ').trim();
  // Only emoji or punctuation ("👋", "??"): nothing was asked, so greet back.
  if (!said) return text.trim().length > 0 && text.trim().length <= 12;
  if (said.length > 60 || /\d/.test(said)) return false;
  const words = said.replace(FILLER, ' ').replace(/\s+/g, ' ').trim();
  // Just "Cleer" or "Cleer team": they are calling us.
  return words === '' || ONLY_HELLOS.test(words);
}
