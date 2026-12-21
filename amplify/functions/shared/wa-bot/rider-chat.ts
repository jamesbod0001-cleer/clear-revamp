import type { WhatsAppInteractive, WhatsAppOption } from '../termii-whatsapp';
import type { RiderJob } from '../rider-chat-ops';
import type { WaSession } from './store';
import { RULES } from '../rules';

/**
 * A rider working a Cleer delivery in WhatsApp chat, with no app and no web page: choose a language, accept or pass on
 * the job, say "I'm here", type the seller's pickup code, say "I'm at the gate", type the buyer's code, report a
 * problem, see jobs and earnings, and talk to Cleer. ID and bank are never typed in chat: they open the secure rider
 * page. Every step runs the same rules as the rider page (shared/rider-web.ts) through the rider gateway.
 *
 * Chat words are in English and Pidgin. Yorùbá, Hausa and Igbo riders get English here for now; their SMS and the
 * rider page are already in their language.
 */
export interface RiderChatDeps {
  jobs(phone: string): Promise<RiderJob[]>;
  act(phone: string, shipmentId: string, action: string, extra?: { code?: string; reason?: string; note?: string }): Promise<{ ok: boolean; message: string; wrongCode?: boolean; triesLeft?: number; closed?: boolean }>;
  setLang(phone: string, lang: string): Promise<void>;
  /** A fresh secure link to the rider page's bank step. */
  bankLink(phone: string, shipmentId: string): Promise<string>;
  now?: () => number;
}
export type RiderOut = { text: string; interactive?: WhatsAppInteractive };
export type RiderResult = { out: RiderOut[]; session: WaSession | null; handoff: boolean };

const LANGS: [string, string][] = [['en', 'English'], ['pcm', 'Pidgin'], ['yo', 'Yorùbá'], ['ha', 'Hausa'], ['ig', 'Igbo']];
const FOOTER = 'Cleer · No app needed';
const ACTIVE = ['CREATED', 'BOOKED', 'PICKED_UP', 'IN_TRANSIT', 'OUT_FOR_DELIVERY', 'RETURNING', 'ISSUE'];
const ON_THE_WAY = ['PICKED_UP', 'IN_TRANSIT', 'OUT_FOR_DELIVERY'];
const naira = (n: number) => `₦${Math.round(n).toLocaleString('en-NG')}`;
/** Lagos day (UTC+1), for "today" in jobs and earnings. */
const lagosDay = (ms: number) => new Date(ms + 3_600_000).toISOString().slice(0, 10);

type L = 'en' | 'pcm';
const W: Record<L, Record<string, string>> = {
  en: {
    lang: 'Which language do you want?\nTap one, or type its number.', langBtn: 'Choose language',
    job: '*New delivery job · {ref}*\nPick up a parcel from {s}.{pickup}{drop}{item}{fee}', pickupL: '\nPickup: {v}', dropL: '\nDrop-off: {v}', itemL: '\nItem: {v}', feeL: '\nYou get: {v} · Cleer pays it to your bank', feeBankL: '\nYou get: {v} · paid to {bank}', km: 'about {k} km', hint: '\n\n_No buttons on this phone? Type the number: {list}_',
    accept: 'Accept job', acceptFee: 'Accept job · {f}', pass: 'Not for me', passed: 'Job passed on. Thank you.',
    waitFee: '⏳ Fee accepted. Waiting for it to be paid. Don’t pick up yet. We’ll message you here when it is.',
    secured: '🔒 Your fee is secured. Go and pick up the parcel.{addr}', goPickup: '*Go to pickup · {ref}*{addr}', here: 'I’m here', map: 'Open map', call: 'Call {n}',
    askPickup: '{s} has been told you’ve arrived.\n\nAsk {s} for the 4-digit code and type it here. Check the sealed parcel first. Don’t take it without the code.',
    pickupWrong: '❌ That code isn’t right. Ask {s} for the 4-digit code again.',
    toBuyer: '✅ Code correct. You have the parcel.\n\n*Take it to {b}*{addr}\nCall {b} if you can’t find the place.', gate: 'I’m at the gate', fail: 'I couldn’t deliver',
    live: '📍 Tap + then Location and share your live location here for 1 hour, so {b} can see you coming. It stops when you deliver.',
    askDoor: '{b} has been told you’re outside.\n\nAsk {b} for the 6-digit code and type it here. Let {b} check the parcel in front of you. Keep it until the code works.',
    doorWrong: '❌ That code isn’t right. Ask {b} to read it again. {n} tries left.\nDon’t hand over the parcel yet.',
    delivered: '✅ *Delivered. Thank you.*\n{ref} · handed to {b} at {t}.',
    bank: '*Add your bank to receive {f}*\nUse an account in your own name. We check your NIN or BVN once, with a selfie, on a secure Cleer page.\n\nAdd bank on a secure Cleer page: {link}\n\n🔒 We never ask for bank details, NIN or a PIN in this chat.',
    paid: '💸 *{f} sent to your bank*\n{bank}\nJob {ref} · {t}', receipt: 'Get receipt', receiptText: '*Cleer receipt*\nJob {ref}\nDelivery fee: {f}\nPaid to: {bank}\nSent: {t}', paidNext: 'From now on your fee goes straight to this account. No need to add it again.',
    backCalling: '*Taking it back*\nWe’re calling {b} now. If {b} calls you, tap the button below. If not, take it back to {s}. Ask for their 4-digit return code and type it here.', returnWrong: '❌ That code isn’t right. Ask {s} for their 4-digit code again.', returned: '✅ *Parcel returned. Thank you.*\n{s} has it back. Cleer will sort out what happens next.', staffD: 'A person will reply here',
    why: 'Why couldn’t you deliver?\nTap one, or type its number. Keep the parcel safe.', whyBtn: 'Choose a reason',
    rUNREACHABLE: 'Buyer not picking up', rREFUSED: 'Buyer refused it', rWRONG_ADDRESS: 'Wrong address', rITEM_PROBLEM: 'Problem with parcel', rOTHER: 'Something else', rOTHERd: 'Type it here',
    typeIt: 'Tell us what happened in a few words.', reported: 'Problem recorded. {s} and the buyer have been told. A Cleer team member may call you.',
    back: '*Taking it back*\nIf {b} calls you, tap the button below. If not, take it back to {s}. Ask for their 4-digit return code and type it here.', resume: 'Buyer called, go again', staff: 'Talk to Cleer',
    neighbour: '⚠️ Never leave the parcel with a neighbour or gateman without the buyer’s code.',
    menu: 'What do you need?', jobs: 'My jobs today', earn: 'My earnings', earnD: '{f} today',
    noJobs: 'You have no Cleer jobs today.', jobsList: '*Your jobs today*\n{list}', earnings: '*Your earnings*\nToday: {today} from {n} job(s)\nPaid to your bank: {paid}{owed}', owed: '\nStill to come: {v}',
    staffOk: '*A Cleer team member will reply here.*\nTell us what happened and the job number.', closed: 'This job is closed. Type *menu* for your jobs.',
    sDone: 'delivered', sWay: 'on the way', sPick: 'to pick up', sNew: 'new', sBack: 'going back',
    moveDone: 'ℹ️ The buyer changed the address{k}. The new address is below.', moveWait: 'ℹ️ The buyer wants to change the address{k}. They pay {f} extra first. Keep going to the first address until we tell you.',
    moveKm: ' ({k} km from the first)', noMove: 'Can’t go there', noMoveOk: 'Noted. Take it to the first address. The buyer has been told.', options: 'Options',
  },
  pcm: {
    lang: 'Which language you want?\nTap one, or type the number.', langBtn: 'Choose language',
    job: '*New delivery work · {ref}*\nCollect parcel from {s}.{pickup}{drop}{item}{fee}', pickupL: '\nPickup: {v}', dropL: '\nDrop-off: {v}', itemL: '\nItem: {v}', feeL: '\nYou go collect: {v} · Cleer go pay am enter your bank', feeBankL: '\nYou go collect: {v} · e go enter {bank}', km: 'like {k} km', hint: '\n\n_Button no dey your phone? Type the number: {list}_',
    accept: 'Accept the work', acceptFee: 'Accept · {f}', pass: 'No be for me', passed: 'You don pass the work. Thank you.',
    waitFee: '⏳ You don accept. Dem never pay the money. No collect parcel yet. We go message you here when dem pay.',
    secured: '🔒 Your money don secure. Go collect the parcel.{addr}', goPickup: '*Go pickup · {ref}*{addr}', here: 'I don reach', map: 'Open map', call: 'Call {n}',
    askPickup: 'We don tell {s} say you don reach.\n\nAsk {s} for the 4-digit code, type am here. Check the parcel first. No collect am without the code.',
    pickupWrong: '❌ The code no correct. Ask {s} for the 4-digit code again.',
    toBuyer: '✅ Code correct. You don collect the parcel.\n\n*Carry am go give {b}*{addr}\nCall {b} if you no see the place.', gate: 'I dey the gate', fail: 'I no fit deliver',
    live: '📍 Tap + then Location, share your live location here for 1 hour, make {b} see you dey come. E go stop when you deliver.',
    askDoor: 'We don tell {b} say you dey outside.\n\nAsk {b} for the 6-digit code, type am here. Make {b} check the parcel for your front. Hold am till the code work.',
    doorWrong: '❌ The code no correct. Make {b} read am again. {n} tries remain.\nNo give the parcel yet.',
    delivered: '✅ *E don deliver. Thank you.*\n{ref} · {b} collect am {t}.',
    bank: '*Add your bank make you collect {f}*\nUse account wey dey your own name. We go check your NIN or BVN one time, with selfie, for secure Cleer page.\n\nAdd bank for secure Cleer page: {link}\n\n🔒 We no dey ask for bank details, NIN or PIN for this chat.',
    paid: '💸 *Dem don send {f} enter your bank*\n{bank}\nWork {ref} · {t}', receipt: 'Get receipt', receiptText: '*Cleer receipt*\nWork {ref}\nDelivery money: {f}\nPaid to: {bank}\nSent: {t}', paidNext: 'From now your money go enter this account straight. You no need add am again.',
    backCalling: '*Dey carry am back*\nWe dey call {b} now. If {b} call you, press the button for down. If e no call, carry am back to {s}. Ask dem for their 4-digit return code, type am here.', returnWrong: '❌ The code no correct. Ask {s} for their 4-digit code again.', returned: '✅ *Parcel don go back. Thank you.*\n{s} don collect am back. Cleer go sort wetin go happen next.', staffD: 'Person go reply you here',
    why: 'Why you no fit deliver?\nTap one, or type the number. Keep the parcel safe.', whyBtn: 'Choose reason',
    rUNREACHABLE: 'Buyer no dey pick call', rREFUSED: 'Buyer no gree collect', rWRONG_ADDRESS: 'Address no correct', rITEM_PROBLEM: 'Parcel get problem', rOTHER: 'Another thing', rOTHERd: 'Type am here',
    typeIt: 'Tell us wetin happen for few words.', reported: 'We don record the problem. We don tell {s} and the buyer. Cleer fit call you.',
    back: '*Dey carry am back*\nIf {b} call you, press the button for down. If e no call, carry am back to {s}. Ask dem for their 4-digit return code, type am here.', resume: 'Buyer don call', staff: 'Talk to Cleer',
    neighbour: '⚠️ No ever leave the parcel with neighbour or gateman without buyer code.',
    menu: 'Wetin you need?', jobs: 'My work today', earn: 'My money', earnD: '{f} today',
    noJobs: 'You no get Cleer work today.', jobsList: '*Your work today*\n{list}', earnings: '*Your money*\nToday: {today} from {n} work\nDem don pay your bank: {paid}{owed}', owed: '\nWey still dey come: {v}',
    staffOk: '*Cleer person go reply you here.*\nTell us wetin happen and the work number.', closed: 'This work don close. Type *menu* to see your work.',
    sDone: 'delivered', sWay: 'on the way', sPick: 'to collect', sNew: 'new', sBack: 'dey go back',
    moveDone: 'ℹ️ Buyer don change address{k}. The new address dey below.', moveWait: 'ℹ️ Buyer wan change address{k}. E go pay {f} extra first. Dey go the first address until we tell you.',
    moveKm: ' ({k} km from the first one)', noMove: 'I no fit go there', noMoveOk: 'No wahala. Carry am go the first address. We don tell the buyer.', options: 'Options',
  },
};
const tr = (lang: string, k: string, v: Record<string, string | number> = {}) => {
  const l: L = lang === 'pcm' ? 'pcm' : 'en';
  return (W[l][k] ?? W.en[k] ?? k).replace(/\{(\w+)\}/g, (_, n) => String(v[n] ?? ''));
};
const cut = (s: string, n: number) => s.length > n ? `${s.slice(0, n - 1)}…` : s;
/** Buttons for up to three choices, a list for more (WhatsApp allows three buttons). */
const choices = (body: string, options: WhatsAppOption[]): WhatsAppInteractive => options.length <= 3 ? buttons(body, options)
  : { kind: 'list', body, button: 'Options', footer: FOOTER, sections: [{ title: 'Options', options: options.map(o => ({ ...o, title: cut(o.title, 24) })) }] };
const buttons = (body: string, options: WhatsAppOption[]): WhatsAppInteractive => ({ kind: 'buttons', header: RULES.whatsapp.brand, body, footer: FOOTER, options: options.map(o => ({ ...o, title: cut(o.title, 20) })) });
/** "9:53 AM" in Lagos (UTC+1). */
export const lagosClock = (ms: number) => { const d = new Date(ms + 3_600_000), h = d.getUTCHours(); return `${h % 12 || 12}:${String(d.getUTCMinutes()).padStart(2, '0')} ${h < 12 ? 'AM' : 'PM'}`; };
const bankOf = (f: { bankName?: string | null; bankLast4: string | null } | null | undefined) => f?.bankLast4 ? `${f.bankName ?? 'Bank'} •••• ${f.bankLast4}` : null;
const mapLink = (p: { address?: string | null; lat?: number; lng?: number } | null) => !p ? null : typeof p.lat === 'number' && typeof p.lng === 'number'
  ? `https://www.google.com/maps/search/?api=1&query=${p.lat},${p.lng}` : p.address ? `https://www.google.com/maps/search/?api=1&query=${encodeURIComponent(p.address)}` : null;

/** Words that start or return to the rider chat. */
export const RIDER_WORDS = /^(menu|hi|hello|start|job|jobs|rider|my jobs|earnings)[.! ]*$/i;
/** Whether this message belongs to the rider chat rather than the customer assistant. */
export const isRiderTurn = (session: WaSession | null, choiceId?: string, text = '') =>
  !!choiceId?.startsWith('r_') || (!!session?.step?.startsWith('rider') && !choiceId?.startsWith('wa_')) || /^rider[.! ]*$/i.test(text.trim());

/** The job the rider is working now: one in progress first, then the newest offer. */
export function currentJob(jobs: RiderJob[]): RiderJob | null {
  const open = jobs.filter(j => ACTIVE.includes(j.status) && !j.declined);
  return open.find(j => j.accepted || ON_THE_WAY.includes(j.status) || j.status === 'RETURNING') ?? open[0] ?? null;
}

export async function riderChat(phone: string, text: string, choiceId: string | undefined, session: WaSession | null, d: RiderChatDeps): Promise<RiderResult> {
  const out: RiderOut[] = [];
  const say = (t: string) => out.push({ text: t });
  const ask = (i: WhatsAppInteractive) => out.push({ text: i.body, interactive: i });
  let lang: string = session?.draft?.lang ?? '';
  let step = session?.step ?? 'rider';
  let jobId: string | undefined = session?.draft?.jobId;
  let choice = choiceId;
  const typed = text.trim();
  // A typed number picks from the last buttons or list, for phones that can't tap.
  if (!choice && /^\d$/.test(typed) && session?.options?.[Number(typed) - 1]) choice = session.options[Number(typed) - 1];
  let options: string[] | undefined;
  let handoff = false;
  const keep = (i: WhatsAppInteractive) => {
    if (i.kind === 'buttons') i = { ...i, body: i.body + tr(lang || 'en', 'hint', { list: i.options.map((o, n) => `${n + 1} ${o.title}`).join(' · ') }) };
    ask(i); options = i.kind === 'buttons' ? i.options.map(o => o.id) : i.sections.flatMap(s => s.options.map(o => o.id)); };

  const langMenu = (): WhatsAppInteractive => ({ kind: 'list', body: tr('en', 'lang'), button: tr('en', 'langBtn'), footer: FOOTER,
    sections: [{ title: 'Language', options: LANGS.map(([id, title]) => ({ id: `r_lang:${id}`, title })) }] });

  if (choice?.startsWith('r_lang:')) {
    lang = choice.slice(7);
    if (!LANGS.some(([id]) => id === lang)) lang = 'en';
    await d.setLang(phone, lang);
    choice = undefined;
  }
  if (!lang) {
    keep(langMenu());
    return { out, session: { step: 'rider', draft: { lang: '' }, options }, handoff };
  }

  const jobs = await d.jobs(phone);
  const byId = (id?: string) => jobs.find(j => j.id === id) ?? null;
  const [verb, id] = (choice ?? '').split(':');
  let job = byId(id) ?? byId(jobId) ?? currentJob(jobs);
  const s = (j: RiderJob | null) => j?.pickup?.name ?? 'the seller';
  const b = (j: RiderJob | null) => j?.buyer?.name ?? 'the buyer';
  const act = async (j: RiderJob, action: string, extra?: { code?: string; reason?: string; note?: string }) => d.act(phone, j.id, action, extra);
  let calling = false;
  const callLine = (name: string, p?: string | null) => p ? say(`📞 ${tr(lang, 'call', { n: name })}: ${p}`) : undefined;

  /** What the rider sees for a job at its current step. */
  const show = async (j: RiderJob | null) => {
    if (!j) { step = 'rider'; return menu(); }
    jobId = j.id;
    if (j.declined || (!j.canAct && !j.done && !['CREATED'].includes(j.status))) { step = 'rider'; say(tr(lang, 'closed')); return; }
    if (!j.accepted && ['CREATED', 'BOOKED'].includes(j.status) && !(j.fee?.accepted)) {
      const body = tr(lang, 'job', { ref: j.ref, s: s(j), pickup: j.pickup?.address ? tr(lang, 'pickupL', { v: j.pickup.address }) : '',
        drop: j.dropArea || j.dropKm != null ? tr(lang, 'dropL', { v: [j.dropArea, j.dropKm != null ? tr(lang, 'km', { k: j.dropKm }) : ''].filter(Boolean).join(' · ') }) : '', item: j.item ? tr(lang, 'itemL', { v: j.item }) : '',
        fee: !j.fee ? '' : bankOf(j.fee) ? tr(lang, 'feeBankL', { v: naira(j.fee.amount), bank: bankOf(j.fee)! }) : tr(lang, 'feeL', { v: naira(j.fee.amount) }) });
      step = 'rider';
      return keep(buttons(body, [{ id: `r_accept:${j.id}`, title: j.fee ? tr(lang, 'acceptFee', { f: naira(j.fee.amount) }) : tr(lang, 'accept') }, { id: `r_pass:${j.id}`, title: tr(lang, 'pass') }]));
    }
    if (j.status === 'CREATED') { step = 'rider'; return say(tr(lang, 'waitFee')); }
    // The buyer changed the address before the first try (rider-new-address.ts): say so, and offer "Can't go there".
    const mv = j.move && j.canAct && (j.status === 'BOOKED' || ON_THE_WAY.includes(j.status)) ? j.move : null;
    if (mv) say(tr(lang, mv.state === 'MOVED' ? 'moveDone' : 'moveWait', { k: mv.km != null ? tr(lang, 'moveKm', { k: mv.km }) : '', f: naira(mv.extra ?? 0) }));
    const noMove = mv ? [{ id: `r_nomove:${j.id}`, title: tr(lang, 'noMove') }] : [];
    if (j.status === 'BOOKED' && !j.arrived) {
      step = 'rider';
      const opts: WhatsAppOption[] = [{ id: `r_here:${j.id}`, title: tr(lang, 'here') }];
      if (mapLink(j.pickup)) opts.push({ id: `r_map:${j.id}`, title: tr(lang, 'map') });
      if (j.pickup?.phone) opts.push({ id: `r_callseller:${j.id}`, title: tr(lang, 'call', { n: s(j) }) });
      const addr = j.pickup?.address ? `\n${j.pickup.address}` : '';
      return keep(choices(j.fee ? tr(lang, 'secured', { addr }) : tr(lang, 'goPickup', { ref: j.ref, addr }), [...opts, ...noMove]));
    }
    if (j.status === 'BOOKED') { step = 'rider:pickupCode'; if (mv) keep(choices(tr(lang, 'askPickup', { s: s(j) }), noMove)); else say(tr(lang, 'askPickup', { s: s(j) })); return; }
    if (ON_THE_WAY.includes(j.status) && j.atDoor) { step = 'rider:doorCode'; return say(tr(lang, 'askDoor', { b: b(j) })); }
    if (ON_THE_WAY.includes(j.status)) {
      step = 'rider';
      const opts: WhatsAppOption[] = [{ id: `r_gate:${j.id}`, title: tr(lang, 'gate') }];
      if (j.buyer?.phone) opts.push({ id: `r_callbuyer:${j.id}`, title: tr(lang, 'call', { n: b(j) }) });
      opts.push({ id: `r_fail:${j.id}`, title: tr(lang, 'fail') }, ...noMove);
      return keep(choices(tr(lang, 'toBuyer', { b: b(j), addr: j.buyer?.address ? `\n${j.buyer.address}` : '' }).replace(/^.*\n\n/, ''), opts));
    }
    if (j.status === 'RETURNING') {
      step = 'rider';
      return keep(buttons(tr(lang, calling ? 'backCalling' : 'back', { b: b(j), s: s(j) }), [{ id: `r_resume:${j.id}`, title: tr(lang, 'resume') },
        ...(j.pickup?.phone ? [{ id: `r_callseller:${j.id}`, title: tr(lang, 'call', { n: s(j) }) }] : []), { id: 'r_staff', title: tr(lang, 'staff'), description: tr(lang, 'staffD') }]));
    }
    if (j.done && j.fee?.bankDue) { step = 'rider'; return say(tr(lang, 'bank', { f: naira(j.fee.amount), link: await d.bankLink(phone, j.id) })); }
    step = 'rider';
    return menu();
  };
  const menu = () => {
    const today = lagosDay((d.now ?? Date.now)());
    const earned = jobs.filter(j => j.fee && j.deliveredAt && lagosDay(Date.parse(j.deliveredAt)) === today).reduce((t, j) => t + (j.fee?.amount ?? 0), 0);
    keep(buttons(tr(lang, 'menu'), [{ id: 'r_jobs', title: tr(lang, 'jobs') }, { id: 'r_earn', title: tr(lang, 'earn'), description: tr(lang, 'earnD', { f: naira(earned) }) }, { id: 'r_staff', title: tr(lang, 'staff'), description: tr(lang, 'staffD') }]));
  };

  switch (verb) {
    case 'r_accept': {
      if (!job) break;
      const r = job.fee ? await act(job, 'acceptFee') : await act(job, 'accept');
      if (!r.ok) { say(r.message); break; }
      // A job with a fee waits for it to be paid in; one without goes straight to pickup.
      if (job.fee) { say(tr(lang, 'waitFee')); step = 'rider'; }
      else await show({ ...job, accepted: true });
      break;
    }
    case 'r_pass': {
      if (!job) break;
      const r = await act(job, 'decline');
      say(r.ok ? tr(lang, 'passed') : r.message);
      jobId = undefined; step = 'rider';
      break;
    }
    case 'r_here': {
      if (!job) break;
      if (!job.accepted) { const a = await act(job, 'accept'); if (!a.ok) { say(a.message); break; } }
      const r = await act(job, 'arrived');
      if (!r.ok) { say(r.message); break; }
      step = 'rider:pickupCode'; say(tr(lang, 'askPickup', { s: s(job) }));
      break;
    }
    case 'r_map': { const l = mapLink(ON_THE_WAY.includes(job?.status ?? '') ? job!.buyer : job?.pickup ?? null); if (l) say(`📍 ${l}`); break; }
    case 'r_callseller': if (job) callLine(s(job), job.pickup?.phone); break;
    case 'r_callbuyer': if (job) callLine(b(job), job.buyer?.phone); break;
    case 'r_gate': {
      if (!job) break;
      const r = await act(job, 'atGate');
      if (!r.ok) { say(r.message); break; }
      step = 'rider:doorCode'; say(tr(lang, 'askDoor', { b: b(job) }));
      break;
    }
    case 'r_fail': {
      if (!job) break;
      step = 'rider:reason';
      keep({ kind: 'list', body: tr(lang, 'why'), button: tr(lang, 'whyBtn'), footer: FOOTER, sections: [{ title: tr(lang, 'whyBtn'), options: [
        ...['UNREACHABLE', 'REFUSED', 'WRONG_ADDRESS', 'ITEM_PROBLEM'].map(r => ({ id: `r_reason:${r}`, title: cut(tr(lang, `r${r}`), 24) })),
        { id: 'r_reason:OTHER', title: tr(lang, 'rOTHER'), description: tr(lang, 'rOTHERd') }] }] });
      break;
    }
    case 'r_reason': {
      if (!job) break;
      if (id === 'OTHER') { step = 'rider:note'; say(tr(lang, 'typeIt')); break; }
      const r = await act(job, 'couldntDeliver', { reason: id });
      if (!r.ok) { say(r.message); break; }
      calling = /calling the buyer/i.test(r.message);
      say(tr(lang, 'neighbour'));
      await show({ ...job, status: 'RETURNING' });
      break;
    }
    case 'r_nomove': {
      if (!job) break;
      const r = await act(job, 'noNewAddress');
      say(r.ok ? tr(lang, 'noMoveOk') : r.message);
      if (r.ok) await show({ ...((await d.jobs(phone)).find(j => j.id === job!.id) ?? job), move: null });
      break;
    }
    case 'r_resume': {
      if (!job) break;
      const r = await act(job, 'resume');
      if (!r.ok) { say(r.message); break; }
      await show({ ...job, status: 'OUT_FOR_DELIVERY', atDoor: false });
      break;
    }
    case 'r_jobs': {
      const today = lagosDay((d.now ?? Date.now)());
      const list = jobs.filter(j => !j.declined && (ACTIVE.includes(j.status) || (j.deliveredAt && lagosDay(Date.parse(j.deliveredAt)) === today)));
      if (!list.length) { say(tr(lang, 'noJobs')); break; }
      const word = (j: RiderJob) => j.done ? tr(lang, 'sDone') : ON_THE_WAY.includes(j.status) ? tr(lang, 'sWay') : j.status === 'RETURNING' ? tr(lang, 'sBack') : j.accepted ? tr(lang, 'sPick') : tr(lang, 'sNew');
      say(tr(lang, 'jobsList', { list: list.map(j => `• ${j.ref} · ${s(j)} · ${word(j)}${j.fee ? ` · ${naira(j.fee.amount)}` : ''}`).join('\n') }));
      break;
    }
    case 'r_earn': {
      const today = lagosDay((d.now ?? Date.now)());
      const done = jobs.filter(j => j.fee && j.deliveredAt && lagosDay(Date.parse(j.deliveredAt)) === today);
      const paid = jobs.filter(j => j.fee?.paidAt && lagosDay(Date.parse(j.fee.paidAt)) === today).reduce((t, j) => t + j.fee!.amount, 0);
      const owed = jobs.filter(j => j.fee && j.done && !j.fee.paidAt).reduce((t, j) => t + j.fee!.amount, 0);
      say(tr(lang, 'earnings', { today: naira(done.reduce((t, j) => t + j.fee!.amount, 0)), n: done.length, paid: naira(paid), owed: owed ? tr(lang, 'owed', { v: naira(owed) }) : '' }));
      // The last fee paid out, with where it went and a receipt to keep.
      const last = jobs.filter(j => j.fee?.paidAt).sort((x, y) => Date.parse(y.fee!.paidAt!) - Date.parse(x.fee!.paidAt!))[0];
      if (last) {
        keep(buttons(tr(lang, 'paid', { f: naira(last.fee!.amount), bank: bankOf(last.fee) ?? '', ref: last.ref, t: lagosClock(Date.parse(last.fee!.paidAt!)) }), [{ id: `r_receipt:${last.id}`, title: tr(lang, 'receipt') }]));
        if (bankOf(last.fee)) say(tr(lang, 'paidNext'));
      }
      const due = jobs.find(j => j.done && j.fee?.bankDue);
      if (due) say(tr(lang, 'bank', { f: naira(due.fee!.amount), link: await d.bankLink(phone, due.id) }));
      break;
    }
    case 'r_receipt': {
      // A receipt in the chat, from the job itself: the fee, where it went and when.
      const paid = jobs.find(j => j.id === id && j.fee?.paidAt);
      if (paid) say(tr(lang, 'receiptText', { ref: paid.ref, f: naira(paid.fee!.amount), bank: bankOf(paid.fee) ?? '', t: lagosClock(Date.parse(paid.fee!.paidAt!)) }));
      break;
    }
    case 'r_staff': handoff = true; say(tr(lang, 'staffOk')); step = 'rider'; break;
    case 'r_menu': menu(); break;
    default: {
      // Typed words: a code at the code steps, a note at the problem step, otherwise the current job.
      const digits = typed.replace(/\s+/g, '');
      if (step === 'rider:pickupCode' && job && /^\d{4}$/.test(digits)) {
        const r = await act(job, 'pickup', { code: digits });
        if (r.wrongCode || !r.ok) { say(r.wrongCode ? tr(lang, 'pickupWrong', { s: s(job) }) : r.message); break; }
        say(tr(lang, 'toBuyer', { b: b(job), addr: '' }).split('\n\n')[0]);
        // The buyer's details come with the parcel; read them again now that pickup is recorded.
        const fresh = (await d.jobs(phone)).find(j => j.id === job!.id) ?? { ...job, status: 'PICKED_UP' };
        await show(fresh);
        say(tr(lang, 'live', { b: b(fresh) }));
        break;
      }
      // Back with the seller: the seller's 4-digit return code confirms it (shared/rider-return.ts).
      if (job && job.status === 'RETURNING' && /^\d{4}$/.test(digits)) {
        const r = await act(job, 'returned', { code: digits });
        say(/^Return confirmed/.test(r.message ?? '') ? tr(lang, 'returned', { s: s(job) }) : /doesn’t match/.test(r.message ?? '') ? tr(lang, 'returnWrong', { s: s(job) }) : r.message);
        break;
      }
      if (step === 'rider:doorCode' && job && /^\d{6}$/.test(digits)) {
        const r = await act(job, 'delivered', { code: digits });
        if (r.wrongCode) { say(tr(lang, 'doorWrong', { b: b(job), n: r.triesLeft ?? 0 })); break; }
        if (!r.ok) { say(r.message); break; }
        const t = lagosClock((d.now ?? Date.now)());
        say(tr(lang, 'delivered', { ref: job.ref, b: b(job), t }));
        step = 'rider';
        if (job.fee && job.fee.bankLast4) say(tr(lang, 'feeBankL', { v: naira(job.fee.amount), bank: bankOf(job.fee)! }).trim());
        if (job.fee && !job.fee.bankLast4) say(tr(lang, 'bank', { f: naira(job.fee.amount), link: await d.bankLink(phone, job.id) }));
        break;
      }

      if (step === 'rider:note' && job && typed.length >= 5 && !RIDER_WORDS.test(typed)) {
        const r = await act(job, 'problem', { note: typed.slice(0, 500) });
        say(r.ok ? tr(lang, 'reported', { s: s(job) }) : r.message);
        step = 'rider';
        break;
      }
      if (job?.move && /^(no ?address|can(no|’|')?t go( there)?|i no fit go( there)?)[.! ]*$/i.test(typed)) {
        const r = await act(job, 'noNewAddress');
        say(r.ok ? tr(lang, 'noMoveOk') : r.message);
        break;
      }
      if (/^(menu)[.! ]*$/i.test(typed)) { menu(); step = 'rider'; break; }
      await show(job);
    }
  }
  return { out, session: { step, draft: { lang, jobId }, options }, handoff };
}
