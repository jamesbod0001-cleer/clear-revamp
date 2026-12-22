/**
 * Texts sent to a rider (SMS and voice), in the language the seller picked for them. Short, plain words, no jargon:
 * many riders read little English and pay per SMS. English and Pidgin are written in-house; Yoruba, Hausa and Igbo are
 * drafts to be checked by a native speaker before launch.
 */
export const RIDER_LANGS = ['en', 'pcm', 'yo', 'ha', 'ig'] as const;
export type RiderLang = typeof RIDER_LANGS[number];
export const riderLang = (v: unknown): RiderLang => (RIDER_LANGS as readonly string[]).includes(String(v)) ? v as RiderLang : 'en';

const T: Record<RiderLang, Record<string, string>> = {
  en: {
    drop: 'Cleer job {ref}: deliver to {who}{address}.{call}',
    moved: 'Cleer job {ref}: the buyer changed the address{km}. Deliver to {who}{address}.{call}',
    moveWait: 'Cleer job {ref}: the buyer wants a new address{km} and pays {fee} extra first. Keep going to the first address until we text you.',
    movePaid: 'Cleer job {ref}: the buyer paid the extra. Deliver to {who}{address}.{call}',
    first: 'Cleer job {ref}: pick up a parcel from {seller}{area}. Open: {link}',
    basic: 'Cleer job {ref}: pick up a parcel from {seller}{area}. Dial {ussd} · 1 Picked up · 5 At the gate · 3 Delivered (buyer’s code)',
    voice: 'This is Cleer. Delivery {ref}. Press 1 when you collect it, with the seller’s code. Press 5 at the buyer’s gate. Press 3 then the buyer’s 6-digit code when delivered.',
    fee: 'Cleer job {ref}: you earn {fee}. Open to accept and start: {link}',
    secured: 'Cleer job {ref}: your fee is secured. Go and pick up the parcel.',
    bank: 'Cleer job {ref}: delivered. Add your bank to receive {fee}: {link}',
    sms: 'Cleer job {ref}: pick up a parcel from {seller}{area}. Text {code}: {kw}PICKUP {ref} and the seller’s code · {kw}GATE {ref} at the buyer’s gate · {kw}DELIVERED {ref} and the buyer’s code',
    noaddr: ' Can’t go there? Text {kw}NOADDRESS {ref} to {code}.',
    paid: 'Cleer job {ref}: {fee} sent to your bank {bank}. From now on your fee goes straight to this account.',
  },
  pcm: {
    drop: 'Cleer work {ref}: carry am go give {who}{address}.{call}',
    moved: 'Cleer work {ref}: buyer don change address{km}. Carry am go give {who}{address}.{call}',
    moveWait: 'Cleer work {ref}: buyer want new address{km}, e go pay {fee} extra first. Dey go the first address until we text you.',
    movePaid: 'Cleer work {ref}: buyer don pay the extra. Carry am go give {who}{address}.{call}',
    first: 'Cleer work {ref}: collect parcel from {seller}{area}. Open: {link}',
    basic: 'Cleer work {ref}: collect parcel from {seller}{area}. Dial {ussd} · 1 I don collect · 5 I dey gate · 3 E don deliver (buyer code)',
    voice: 'Na Cleer dey talk. Delivery {ref}. Press 1 when you collect am, with seller code. Press 5 for buyer gate. Press 3 then buyer 6-digit code when you don deliver.',
    fee: 'Cleer work {ref}: you go collect {fee}. Open am to accept and start: {link}',
    secured: 'Cleer work {ref}: your money don secure. Go collect the parcel.',
    bank: 'Cleer work {ref}: you don deliver. Add your bank make you collect {fee}: {link}',
    sms: 'Cleer work {ref}: collect parcel from {seller}{area}. Text {code}: {kw}PICKUP {ref} and seller code · {kw}GATE {ref} for buyer gate · {kw}DELIVERED {ref} and buyer code',
    noaddr: ' You no fit go? Text {kw}NOADDRESS {ref} to {code}.',
    paid: 'Cleer work {ref}: dem don send {fee} enter your bank {bank}. From now your money go enter this account straight.',
  },
  yo: {
    drop: 'Iṣẹ́ Cleer {ref}: gbé e lọ fún {who}{address}.{call}',
    first: 'Iṣẹ́ Cleer {ref}: gba ẹrù lọ́wọ́ {seller}{area}. Ṣí i: {link}',
    basic: 'Iṣẹ́ Cleer {ref}: gba ẹrù lọ́wọ́ {seller}{area}. Tẹ {ussd} · 1 Mo ti gbà á · 5 Mo wà ní ẹnu ọ̀nà · 3 Mo ti fi jíṣẹ́ (kóòdù olùrà)',
    voice: 'Cleer ni. Ìfijíṣẹ́ {ref}. Tẹ 1 nígbà tí o bá gba ẹrù, pẹ̀lú kóòdù olùtajà. Tẹ 5 ní ẹnu ọ̀nà olùrà. Tẹ 3 àti kóòdù olùrà oní-nọ́mbà 6 nígbà tí o bá fi jíṣẹ́.',
    fee: 'Iṣẹ́ Cleer {ref}: o máa gba {fee}. Ṣí i láti gbà á: {link}',
    secured: 'Iṣẹ́ Cleer {ref}: owó rẹ wà ní ààbò. Lọ gba ẹrù náà.',
    bank: 'Iṣẹ́ Cleer {ref}: o ti fi jíṣẹ́. Fi àkáǹtì rẹ kún un láti gba {fee}: {link}',
    sms: 'Iṣẹ́ Cleer {ref}: gba ẹrù lọ́wọ́ {seller}{area}. Fèsì → {code}: {kw}PICKUP {ref} àti kóòdù olùtajà · {kw}GATE {ref} ní ẹnu ọ̀nà olùrà · {kw}DELIVERED {ref} àti kóòdù olùrà',
    paid: 'Iṣẹ́ Cleer {ref}: a ti fi {fee} ránṣẹ́ sí àkáǹtì rẹ {bank}. Láti ìsinsìnyí owó rẹ yóò lọ tààrà sí àkáǹtì yìí.',
  },
  ha: {
    drop: 'Aikin Cleer {ref}: kai wa {who}{address}.{call}',
    first: 'Aikin Cleer {ref}: karɓi kaya daga {seller}{area}. Buɗe: {link}',
    basic: 'Aikin Cleer {ref}: karɓi kaya daga {seller}{area}. Danna {ussd} · 1 Na karɓa · 5 Ina bakin ƙofa · 3 Na kai (lambar mai saye)',
    voice: 'Wannan Cleer ce. Isarwa {ref}. Danna 1 idan ka karɓi kaya, da lambar mai sayarwa. Danna 5 a bakin ƙofar mai saye. Danna 3 sannan lambar mai saye mai lambobi 6 idan ka kai.',
    fee: 'Aikin Cleer {ref}: za ka samu {fee}. Buɗe don karɓa: {link}',
    secured: 'Aikin Cleer {ref}: kuɗinka sun tsaru. Je ka karɓi kayan.',
    bank: 'Aikin Cleer {ref}: ka kai. Saka bankinka don karɓar {fee}: {link}',
    sms: 'Aikin Cleer {ref}: karɓi kaya daga {seller}{area}. Amsa → {code}: {kw}PICKUP {ref} da lambar mai sayarwa · {kw}GATE {ref} a bakin ƙofa · {kw}DELIVERED {ref} da lambar mai saye',
    paid: 'Aikin Cleer {ref}: an tura {fee} zuwa bankinka {bank}. Daga yanzu kuɗinka za su shiga wannan asusu kai tsaye.',
  },
  ig: {
    drop: 'Ọrụ Cleer {ref}: bugara {who}{address}.{call}',
    first: 'Ọrụ Cleer {ref}: nara ngwongwo n’aka {seller}{area}. Mepee: {link}',
    basic: 'Ọrụ Cleer {ref}: nara ngwongwo n’aka {seller}{area}. Pịa {ussd} · 1 Anaala m · 5 Anọ m n’ọnụ ụzọ · 3 E nyefere (koodu onye na-azụ)',
    voice: 'Nke a bụ Cleer. Nnyefe {ref}. Pịa 1 mgbe ị natara ya, ya na koodu onye na-ere. Pịa 5 n’ọnụ ụzọ onye na-azụ. Pịa 3 na koodu ọnụọgụ 6 nke onye na-azụ mgbe i nyefere ya.',
    fee: 'Ọrụ Cleer {ref}: ị ga-enweta {fee}. Mepee ka ị nabata: {link}',
    secured: 'Ọrụ Cleer {ref}: ego gị dị nchebe. Gaa nara ngwongwo ahụ.',
    bank: 'Ọrụ Cleer {ref}: i nyefere ya. Tinye akaụntụ gị ka ị nata {fee}: {link}',
    sms: 'Ọrụ Cleer {ref}: nara ngwongwo n’aka {seller}{area}. Zaa → {code}: {kw}PICKUP {ref} na koodu onye na-ere · {kw}GATE {ref} n’ọnụ ụzọ · {kw}DELIVERED {ref} na koodu onye na-azụ',
    paid: 'Ọrụ Cleer {ref}: ezigala {fee} n’akaụntụ gị {bank}. Site ugbu a ego gị ga-aba n’akaụntụ a ozugbo.',
  },
};

/** The deployment's USSD code (USSD_CODE). Empty until the short code is live: then no rider is told to dial one. */
export const ussdCode = () => (process.env.USSD_CODE ?? '').trim();

/**
 * Where riders text their replies: SMS_REPLY_TO is the short code, then the keyword a shared code routes by
 * ("20345 CLEER"), or the code alone for Cleer's own. Empty until one is live: a text from the "Cleer" name can't be
 * replied to, so until then no rider is told to reply.
 */
export function smsReplyTo(source: Record<string, string | undefined> = process.env): { code: string; keyword: string } | null {
  const [code, keyword = ''] = (source.SMS_REPLY_TO ?? '').trim().toUpperCase().split(/\s+/);
  return code && /^\d{3,8}$/.test(code) ? { code, keyword } : null;
}

/**
 * One rider text with its blanks filled. `area` is the pickup area, e.g. "Allen Avenue, Ikeja" (optional). With no
 * `ussd` code, a basic phone is texted the SMS replies instead of a code to dial; with no reply code either, the link.
 */
export function riderText(lang: unknown, key: 'first' | 'basic' | 'sms' | 'voice' | 'fee' | 'secured' | 'bank' | 'drop' | 'paid' | 'moved' | 'moveWait' | 'movePaid', v: { ref?: string; seller?: string; area?: string; link?: string; ussd?: string; fee?: string; who?: string; address?: string; call?: string; bank?: string; km?: string }) {
  const l = riderLang(lang);
  const fill: Record<string, string> = {
    ref: v.ref ?? '', seller: v.seller || (l === 'en' ? 'the seller' : l === 'pcm' ? 'the seller' : '…'), area: v.area ? `, ${v.area}` : '',
    link: v.link ?? '', ussd: v.ussd ?? '', fee: v.fee ?? '',
    who: v.who ?? '', address: v.address ?? '', call: v.call ?? '', bank: v.bank ?? '', km: v.km ?? '',
  };
  const reply = smsReplyTo();
  if (key === 'basic' && !fill.ussd) key = reply ? 'sms' : 'first';
  fill.code = reply?.code ?? ''; fill.kw = reply?.keyword ? `${reply.keyword} ` : '';
  const ref = key === 'voice' ? String(v.ref ?? '').split('').join(' ') : fill.ref;
  const text = (T[l][key] ?? T.en[key]) + (reply && (key === 'moved' || key === 'movePaid') ? T[l].noaddr ?? T.en.noaddr : '');
  return text.replace(/\{(\w+)\}/g, (_, k) => k === 'ref' ? ref : fill[k] ?? '');
}
