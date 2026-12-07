import { reminderPoints, urgencyPhase, RULES } from '../../rules.js';
import { naira, clock, dayTime, isLagosTz } from '../../lib/format.js';

const PAL = {
  calm: ['Needs you today', 'Check your {item} today', '#EEFDF3', '#BFF5D3', '#04190C', '#296B42', '#005833', '#3B935C', 'ph-package'],
  soon: ['Time’s running', 'Check your {item} soon', '#FDF0E1', '#EBDBC7', '#3D2300', '#563105', '#B86E00', '#E8A317', 'ph-hourglass-medium'],
  urgent: ['Last chance', 'Report now or it releases', '#FBEEF2', '#F2C4CF', '#3D0A0B', '#5C0F11', '#9F1B1D', '#9F1B1D', 'ph-warning'],
  paused: ['Paused by Cleer', 'Release is on hold', '#EBF1FC', '#C2CBDE', '#030551', '#1D3B75', '#365287', '#365287', 'ph-pause-circle'],
  closed: ['Releasing', 'The window has ended', '#F2F3F2', '#E2E3E4', '#1C211C', '#424742', '#424742', '#9B9E9B', 'ph-lock-simple-open'],
};

/**
 * Pure view-model for the delivered-item card (unit-tested in tests/rules.test.js).
 * @param {{ now:number, releaseEligibleAt:number, windowMs:number, paused?:boolean, amount:number, seller:string, item:string, tz?:string }} a
 */
export function deliveredCardModel(a) {
  const left = Math.max(0, a.releaseEligibleAt - a.now);
  const phase = urgencyPhase(left, a.windowMs, a.paused);
  const [eyebrow, title, bg, bd, fg, sub, accent, bar, icon] = PAL[phase];
  const who = a.seller || 'the seller', amt = naira(a.amount), item = (a.item || 'item').split(',')[0];
  const perishable = a.windowMs <= RULES.inspection.perishableMs;
  const body = {
    paused: 'Cleer is checking the delivery. Nothing will be released until we update you.',
    urgent: `Little time left. If something’s wrong, report it now. After the deadline ${amt} goes to ${who} automatically.`,
    soon: 'Open it and run the quick check below. Most problems show up in the first few minutes.',
    closed: 'No problem was reported in time, so the money is being released.',
    calm: (perishable ? 'Perishables have 2 hours from delivery.' : `You have ${Math.round(a.windowMs / 3_600_000)} hours from delivery.`) + ' Checking now protects you if anything’s off.',
  }[phase];
  const deadline = new Date(a.releaseEligibleAt), now = new Date(a.now);
  const tz = a.tz;
  return {
    phase, eyebrow, title: title.replace('{item}', item), body, icon, colors: { bg, bd, fg, sub, accent, bar },
    clock: a.paused ? 'Paused' : clock(left),
    deadline: a.paused ? 'No deadline while paused' : dayTime(deadline, 'Africa/Lagos', now) + ' (Lagos)',
    local: !a.paused && tz && !isLagosTz(tz) ? `That’s ${dayTime(deadline, tz, now)} where you are` : null,
    pct: a.paused ? 100 : Math.max(2, Math.min(100, (left / a.windowMs) * 100)),
    reminders: reminderPoints(a.windowMs).map(r => ({ label: r.key, sent: !a.paused && left <= r.leftMs })),
    urgent: phase === 'urgent', closed: phase === 'closed',
    foot: a.paused ? 'You can still report a problem while the release is paused.' : `After the deadline, ${amt} is released to ${who} and Cleer can’t reverse it.`,
  };
}
