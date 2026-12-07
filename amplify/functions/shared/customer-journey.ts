import { createHash } from 'node:crypto';
import { listAll } from './list-all';
import { redactAdmin } from './admin-redaction';

type Row = Record<string, any>;
export type IdentityDirectory = { users: Row[]; staffIds: string[] };
const iso = (v: any) => { const n = v ? new Date(v).getTime() : NaN; return Number.isFinite(n) ? new Date(n).toISOString() : null; };
const newest = (a: Row, b: Row) => String(b.createdAt ?? '').localeCompare(String(a.createdAt ?? ''));
export function customerState(profile: Row | undefined, native: Row | undefined, reveal = false) {
  const attrs = Object.fromEntries((native?.Attributes ?? []).map((a: any) => [a.Name, a.Value]));
  const proof = (field: string) => native ? attrs[field] === 'true' : null;
  const verification = { sms: proof('phone_number_verified'), email: proof('email_verified') };
  const email = attrs.email ?? profile?.email ?? null, phone = attrs.phone_number ?? profile?.phoneNumber ?? null;
  const given = profile?.legalFirstName ?? profile?.firstName ?? attrs.given_name ?? '', family = profile?.legalLastName ?? profile?.lastName ?? attrs.family_name ?? '';
  const placeholder = given === 'Pending' && family === 'Verification';
  const name = placeholder ? '' : `${given} ${family}`.trim();
  const stage = !native ? 'ACCOUNT_REVIEW' : !native.Enabled || ['FROZEN', 'CLOSED', 'PAUSED'].includes(profile?.accountStatus) ? 'ACCOUNT_RESTRICTED' :
    ['RESET_REQUIRED', 'FORCE_CHANGE_PASSWORD'].includes(native.UserStatus) ? 'PASSWORD_ACTION_REQUIRED' :
    native.UserStatus === 'UNCONFIRMED' || (!verification.sms && !verification.email) ? 'CONTACT_PENDING' :
    !profile ? 'PROFILE_PENDING' : 'PROFILE_CREATED';
  return { id: profile?.id ?? attrs.sub, displayName: name ? reveal ? name : `${given.slice(0, 1)}. ${family.slice(0, 1)}.`.trim() : 'Name not provided',
    email: reveal ? email : email ? '[email hidden]' : null, phoneNumber: reveal ? phone : phone ? `••••${phone.slice(-4)}` : null,
    verification, stage, profileExists: !!profile, nativeStatus: native?.UserStatus ?? 'NOT_FOUND', enabled: native?.Enabled ?? null,
    accountStatus: profile?.accountStatus ?? (native?.Enabled === false ? 'DISABLED' : 'SETUP_PENDING'),
    kycTier: profile?.kycTier ?? (profile ? 'PHONE' : 'NOT_STARTED'), residence: profile?.residence ?? null, country: profile?.countryIso ?? null,
    createdAt: iso(native?.UserCreateDate) ?? profile?.createdAt ?? null, profileCreatedAt: profile?.createdAt ?? null,
    updatedAt: iso(native?.UserLastModifiedDate) ?? profile?.updatedAt ?? null };
}
export async function loadCustomerRecords(client: any, identities: () => Promise<IdentityDirectory>) {
  const [profiles, staff, directory] = await Promise.all([
    listAll<Row>(nextToken => client.models.User.list({ limit: 200, nextToken })),
    listAll<Row>(nextToken => client.models.StaffMember.list({ limit: 200, nextToken })), identities(),
  ]);
  const excluded = new Set([...staff.map(s => s.id), ...directory.staffIds]);
  const rows = new Map<string, { profile?: Row; native?: Row }>();
  for (const p of profiles) if (!excluded.has(p.id)) rows.set(p.id, { profile: p });
  for (const n of directory.users) {
    const id = n.Attributes?.find((a: any) => a.Name === 'sub')?.Value;
    if (id && !excluded.has(id)) rows.set(id, { ...rows.get(id), native: n });
  }
  return rows;
}
export function customerDirectory(records: Awaited<ReturnType<typeof loadCustomerRecords>>, params: Row, reveal = false) {
  const search = String(params.q ?? '').trim().toLowerCase();
  if (search.length > 200) throw new Error('Use up to 200 characters to search customers.');
  const all = [...records.values()].map(r => ({ raw: customerState(r.profile, r.native, true), safe: customerState(r.profile, r.native, reveal) }));
  const validStages = ['CONTACT_PENDING', 'PROFILE_PENDING', 'PROFILE_CREATED', 'PASSWORD_ACTION_REQUIRED', 'ACCOUNT_RESTRICTED', 'ACCOUNT_REVIEW'];
  if (params.stage && !validStages.includes(params.stage)) throw new Error('Invalid registration stage.');
  const filtered = all.filter(r => (!params.stage || r.safe.stage === params.stage) && (!search ||
    [r.raw.id, r.raw.displayName, r.raw.email, r.raw.phoneNumber].some(x => String(x ?? '').toLowerCase().includes(search))))
    .sort((a, b) => newest(a.safe, b.safe) || a.safe.id.localeCompare(b.safe.id));
  const offset = params.after ? filtered.findIndex(r => r.safe.id === params.after) + 1 : 0;
  if (params.after && offset === 0) throw new Error('Customer list changed. Clear filters and refresh.');
  const limit = Number.isInteger(params.limit) ? Math.max(1, Math.min(params.limit, 100)) : 50;
  const selected = filtered.slice(offset, offset + limit).map(r => r.safe);
  return { customers: selected, total: filtered.length, nextCursor: offset + limit < filtered.length ? selected.at(-1)?.id : null,
    summary: { total: all.length, profiles: all.filter(r => r.safe.profileExists).length,
      contactPending: all.filter(r => r.safe.stage === 'CONTACT_PENDING').length,
      profilePending: all.filter(r => r.safe.stage === 'PROFILE_PENDING').length,
      restricted: all.filter(r => r.safe.stage === 'ACCOUNT_RESTRICTED').length },
    snapshotAt: new Date().toISOString() };
}
const pick = (row: Row, keys: string[]) => Object.fromEntries(keys.filter(k => row[k] !== undefined).map(k => [k, row[k]]));
export async function customerJourney(client: any, record: { profile?: Row; native?: Row }, reveal: boolean) {
  const customer = customerState(record.profile, record.native, reveal), id = customer.id;
  const [agreements, identity, business, support, referrals] = await Promise.all([
    listAll<Row>(nextToken => client.models.Agreement.list({ filter: { or: [{ senderId: { eq: id } }, { recipientId: { eq: id } }, { initiatorId: { eq: id } }] }, limit: 200, nextToken })),
    listAll<Row>(nextToken => client.models.IdentityVerification.identityVerificationsByUser({ userId: id }, { nextToken })),
    listAll<Row>(nextToken => client.models.BusinessVerification.businessVerificationsByUser({ userId: id }, { nextToken })),
    listAll<Row>(nextToken => client.models.SupportThread.list({ filter: { userId: { eq: id } }, limit: 200, nextToken })),
    listAll<Row>(nextToken => client.models.Referral.referralsByReferrer({ referrerId: id }, { nextToken })),
  ]);
  const ids = new Set(agreements.map(a => a.id));
  // Bound filter size; no unrelated customer records are returned by the data API.
  const related = async (model: string, field = 'agreementId') => {
    const result: Row[] = [], keys = [...ids];
    for (let offset = 0; offset < keys.length; offset += 25) {
      const or = keys.slice(offset, offset + 25).map(id => ({ [field]: { eq: id } }));
      result.push(...await listAll<Row>(nextToken => client.models[model].list({ filter: { or }, limit: 200, nextToken })));
    }
    return result.filter(r => ids.has(r[field]));
  };
  const [payments, payouts, refunds, deliveries, disputes, history] = await Promise.all([
    related('Transaction'), related('Payout'), related('Refund'), related('Shipment'), related('Dispute'),
    related('StatusHistory', 'entityId'),
  ]);
  const basics = ['id', 'agreementId', 'status', 'amount', 'currency', 'createdAt', 'updatedAt'];
  const timeline = history.filter(h => h.entityType === 'AGREEMENT' && ids.has(h.entityId)).map(h => ({ id: h.id, kind: 'AGREEMENT', entityId: h.entityId,
    title: `${h.oldStatus ?? 'Created'} → ${h.newStatus ?? 'Updated'}`, createdAt: h.createdAt }));
  if (customer.createdAt) timeline.push({ id: 'registration', kind: 'REGISTRATION', entityId: id, title: 'Account registered', createdAt: customer.createdAt });
  if (customer.profileCreatedAt) timeline.push({ id: 'profile', kind: 'PROFILE', entityId: id, title: 'Customer profile created', createdAt: customer.profileCreatedAt });
  timeline.sort(newest);
  return { customer, timeline,
    agreements: agreements.sort(newest).map(a => ({ ...pick(a, ['id', 'shortCode', 'description', 'status', 'amount', 'createdAt', 'updatedAt']), role: a.senderId === id ? 'BUYER' : a.recipientId === id ? 'SELLER' : a.initiatorRole === 'RECIPIENT' ? 'SELLER' : 'BUYER' })),
    verification: [...identity.map(r => ({ ...pick(r, ['id', 'status', 'createdAt']), kind: 'IDENTITY' })), ...business.map(r => ({ ...pick(r, ['id', 'status', 'createdAt']), kind: 'BUSINESS' }))].sort(newest),
    payments: payments.sort(newest).map(r => pick(r, [...basics, 'type'])), payouts: payouts.sort(newest).map(r => pick(r, basics)),
    refunds: refunds.sort(newest).map(r => pick(r, basics)), deliveries: deliveries.sort(newest).map(r => pick(r, ['id', 'agreementId', 'status', 'createdAt', 'updatedAt'])),
    disputes: disputes.sort(newest).map(r => pick(r, ['id', 'agreementId', 'status', 'createdAt', 'updatedAt'])),
    support: support.filter(s => s.channel !== 'WHATSAPP').sort(newest).map(r => ({ ...pick(r, ['id', 'status', 'createdAt']), subject: redactAdmin(r.subject ?? 'Customer support', reveal, 'text') })),
    referrals: referrals.sort(newest).map(r => pick(r, ['id', 'status', 'rewardAmount', 'createdAt'])),
    volume: record.profile ? pick(record.profile, ['lifetimeVolume', 'reservedVolume']) : {}, snapshotAt: new Date().toISOString() };
}
export async function createCustomerCase(client: any, actor: string, name: string, input: Row) {
  const id = String(input.userId ?? ''), subject = String(input.subject ?? '').trim();
  if (!/^[a-zA-Z0-9:_-]{1,128}$/.test(id) || !/^[a-f0-9]{32}$/.test(input.requestId ?? '') || subject.length < 3 || subject.length > 120) throw new Error('Provide a customer, a 3–120 character subject and a valid request ID.');
  const staff = await client.models.StaffMember.get({ id });
  if (staff.errors?.length || staff.data) throw new Error('Support cases must belong to a customer profile.');
  const user = await client.models.User.get({ id });
  if (user.errors?.length || !user.data) throw new Error('Customer profile not found. Incomplete signups must finish verification/profile setup first.');
  const caseId = 'staffcase_' + createHash('sha256').update(`${actor}:${input.requestId}`).digest('hex');
  const row = { id: caseId, userId: id, subject, channel: 'IN_APP', status: 'HUMAN', assignedAdminId: actor,
    assignedAdminName: name, participants: [id], createdAt: new Date().toISOString() };
  const result = await client.models.SupportThread.create(row);
  if (!result.errors?.length && result.data) return caseId;
  const old = await client.models.SupportThread.get({ id: caseId });
  if (old.errors?.length || !old.data || old.data.userId !== id || old.data.subject !== subject) throw new Error('Support case could not be created. Refresh before retrying.');
  return caseId;
}
