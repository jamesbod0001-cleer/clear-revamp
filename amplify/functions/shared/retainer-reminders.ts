import { createHash, randomUUID } from 'node:crypto';
import { fail } from './auth.utils';
import { listAll } from './list-all';
import { retainerPeriod } from './retainer-period';

const digest = (...values: string[]) => createHash('sha256').update(JSON.stringify(values)).digest('hex');
export const retainerAgreementId = (link: string, buyer: string, month: string) => 'RET-' + digest(link, buyer, month);

export function retainerAlertTarget(entityId: unknown) {
  const match = typeof entityId === 'string' && /^retainer:([a-z0-9]{1,100})\/([a-z0-9-]{1,100})$/.exec(entityId);
  return match ? { handle: match[1], slug: match[2] } : null;
}

async function read(client: any, model: string, id: string) {
  const result = await client.models[model].get({ id });
  if (result.errors?.length) throw new Error(`${model} lookup failed`);
  return result.data;
}
const available = (link: any) => link?.active === true && link.monthlyRetainer === true &&
  Number.isFinite(link.amount) && link.amount >= 100;
const allowed = (user: any) => user && !['FROZEN', 'CLOSED'].includes(user.accountStatus);
const nextPeriod = (now: string) => retainerPeriod(retainerPeriod(now).endsAt).month;

async function advance(client: any, current: any, patch: any) {
  const result = await client.graphql({
    query: 'mutation RetainerReminder($input: UpdateRetainerReminderInput!, $condition: ModelRetainerReminderConditionInput) { updateRetainerReminder(input: $input, condition: $condition) { id } }',
    variables: { input: { id: current.id, ...patch }, condition: { state: { eq: current.state },
      nextMonth: { eq: current.nextMonth }, generation: { eq: current.generation } } },
  });
  if (!result.errors?.length && result.data?.updateRetainerReminder?.id) return true;
  const latest = await read(client, 'RetainerReminder', current.id);
  if (latest?.state === current.state && latest?.nextMonth === current.nextMonth && latest?.generation === current.generation) {
    throw new Error('Retainer reminder could not be updated');
  }
  return false;
}

export async function retainerReminderAction(client: any, buyer: any, action: string, linkId: unknown, now = new Date().toISOString()) {
  if (!allowed(buyer) || typeof linkId !== 'string' || !/^[A-Za-z0-9-]{1,100}$/.test(linkId)) fail('NOT_AVAILABLE');
  const id = 'retainer-reminder-' + digest(buyer.id, linkId);
  const current = await read(client, 'RetainerReminder', id);
  if (action === 'retainerReminderStatus') return { enabled: current?.state === 'ACTIVE' };
  if (action === 'stopRetainerReminder') {
    if (current?.state === 'ACTIVE' && !await advance(client, current, { state: 'STOPPED' })) {
      fail('REMINDER_CHANGED', 'This reminder changed. Open the link again and retry.');
    }
    return { enabled: false };
  }
  const link = await read(client, 'PaymentLink', linkId);
  if (!available(link) || link.ownerId === buyer.id || !allowed(await read(client, 'User', link.ownerId))) {
    fail('NOT_AVAILABLE', 'This monthly payment link is not available for reminders.');
  }
  if (current?.state === 'ACTIVE') return { enabled: true };
  const settings = { state: 'ACTIVE', nextMonth: nextPeriod(now), generation: randomUUID() };
  if (current) {
    if (await advance(client, current, settings)) return { enabled: true };
  } else {
    const created = await client.models.RetainerReminder.create({ id, linkId, buyerId: buyer.id, ...settings });
    if (!created.errors?.length && created.data?.id) return { enabled: true };
  }
  if ((await read(client, 'RetainerReminder', id))?.state === 'ACTIVE') return { enabled: true };
  fail('SAVE_FAILED', 'We could not save your reminder. Try again.');
}

export async function runRetainerReminders(client: any, now = new Date().toISOString()) {
  const { month } = retainerPeriod(now);
  const due = await listAll<any>(nextToken => client.models.RetainerReminder.retainerRemindersByMonth(
    { state: 'ACTIVE', nextMonth: { le: month } }, { nextToken },
  ));
  const failures: unknown[] = [];
  for (const row of due) {
    try {
      const current = await read(client, 'RetainerReminder', row.id);
      if (current?.state !== 'ACTIVE' || current.nextMonth > month) continue;
      const [link, buyer] = await Promise.all([
        read(client, 'PaymentLink', current.linkId),
        read(client, 'User', current.buyerId),
      ]);
      if (!available(link) || !allowed(buyer) || !allowed(await read(client, 'User', link.ownerId))) {
        await advance(client, current, { state: 'STOPPED' });
        continue;
      }
      const target = `retainer:${link.handle}/${link.slug}`;
      if (!retainerAlertTarget(target)) throw new Error('Retainer payment link route was invalid');
      const a = await read(client, 'Agreement', retainerAgreementId(link.id, buyer.id, month));
      const attempts = a?.status === 'AWAITING_FUNDING' ? await listAll<any>(nextToken =>
        client.models.Transaction.transactionsByAgreement({ agreementId: a.id },
          { filter: { or: [{ status: { eq: 'PENDING' } }, { status: { eq: 'SUCCESSFUL' } }] }, nextToken })) : [];
      if ((!a || a.status === 'AWAITING_FUNDING') && !attempts.length) {
        const id = 'retainer-due-' + digest(current.id, current.generation, month);
        const result = await client.models.Activity.create({
          id, userId: buyer.id, type: 'AGREEMENT', entityId: target,
          heading: 'Your monthly payment is due', supportingText: `Open Cleer to review and pay for ${String(link.title).slice(0, 90)} this month.`,
          isRead: false, createdAt: now,
        });
        if ((result.errors?.length || !result.data?.id) && !await read(client, 'Activity', id)) {
          throw new Error('Retainer reminder could not be saved');
        }
      }
      await advance(client, current, { nextMonth: nextPeriod(now) });
    } catch (error) {
      failures.push(error);
    }
  }
  if (failures.length) throw new AggregateError(failures, 'Some retainer reminders failed');
}
