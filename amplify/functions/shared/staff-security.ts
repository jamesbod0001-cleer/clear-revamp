import { BlockList, isIP } from 'node:net';
import { createHash } from 'node:crypto';
import { can, ROLE_PERMISSIONS, type Permission, type Role } from './admin-permissions';
import { fail } from './auth.utils';
import { listAll } from './list-all';

export const JIT_PERMISSIONS: Permission[] = ['account.actions', 'kyc.review', 'dispute.decide', 'refund.issue', 'payout.retry', 'risk.manage', 'delivery.manage', 'data.export', 'pii.reveal'];
export const DEFAULT_STAFF_POLICY = { officeOnly: false, allowedCidrs: [] as string[], blockLinkedAccounts: true, alertOffShift: true, requireMoneyReauth: true };
export const parseJson = (value: any) => typeof value === 'string' ? JSON.parse(value) : (value ?? {});
export const sourceIp = (event: any): string | undefined => event.identity?.sourceIp?.[0];
export const staffSessionKey = (event: any) => {
  const claims = event.identity?.claims ?? {};
  const session = claims.origin_jti ?? claims.jti;
  if (!session) fail('REAUTH_REQUIRED', 'Sign in again to confirm this staff session.');
  return createHash('sha256').update(`${event.identity.sub ?? claims.sub}:${session}`).digest('hex');
};

export function ipAllowed(ip: string | undefined, cidrs: unknown): boolean {
  if (!ip || !isIP(ip) || !Array.isArray(cidrs) || !cidrs.length || cidrs.length > 50) return false;
  const block = new BlockList();
  try {
    for (const raw of cidrs) {
      if (typeof raw !== 'string') return false;
      const [address, prefix, extra] = raw.split('/'); const family = isIP(address);
      const bits = prefix === undefined ? (family === 4 ? 32 : 128) : Number(prefix);
      if ((prefix !== undefined && !/^\d+$/.test(prefix)) || extra !== undefined || !family || !Number.isInteger(bits) || bits < 0 || bits > (family === 4 ? 32 : 128)) return false;
      block.addSubnet(address, bits, family === 4 ? 'ipv4' : 'ipv6');
    }
    return block.check(ip, isIP(ip) === 4 ? 'ipv4' : 'ipv6');
  } catch { return false; }
}

export const DEFAULT_STAFF_TIME_ZONE = 'Africa/Lagos';
/** True when `zone` is an IANA time zone this runtime knows (e.g. America/New_York). */
export function validTimeZone(zone: unknown): zone is string {
  if (typeof zone !== 'string' || !/^[A-Za-z_]+(\/[A-Za-z0-9_+-]+){1,2}$/.test(zone)) return false;
  try { new Intl.DateTimeFormat('en-GB', { timeZone: zone }); return true; } catch { return false; }
}
/** Minutes past midnight in the staff member's own zone (daylight saving included). Unknown zones read as Lagos. */
function localMinute(now: Date, zone: string | null | undefined) {
  const parts = new Intl.DateTimeFormat('en-GB', { timeZone: validTimeZone(zone) ? zone : DEFAULT_STAFF_TIME_ZONE, hour: '2-digit', minute: '2-digit', hourCycle: 'h23' }).formatToParts(now);
  const get = (t: string) => Number(parts.find(p => p.type === t)?.value ?? 0);
  return (get('hour') % 24) * 60 + get('minute');
}
export function offShift(shift: string | null | undefined, now = new Date(), timeZone?: string | null): boolean {
  const match = /^(\d{2}):(\d{2})[–-](\d{2}):(\d{2})$/.exec(shift ?? '09:00–17:00');
  if (!match) return true;
  const [, sh, sm, eh, em] = match.map(Number);
  if (sh > 23 || eh > 23 || sm > 59 || em > 59) return true;
  const start = sh * 60 + sm, end = eh * 60 + em;
  const minute = localMinute(now, timeZone);
  if (start === end) return false;
  return start < end ? minute < start || minute >= end : minute >= end && minute < start;
}

export async function staffSecurity(client: any, event: any, staff: any, role: Role) {
  if (staff.role && staff.role !== role) fail('SESSION_CHANGED', 'Your staff role changed. Sign in again.');
  const policyResult = await client.models.StaffSecurityPolicy.get({ id: 'default' });
  if (policyResult.errors?.length) fail('SECURITY_UNAVAILABLE');
  const policy = { ...DEFAULT_STAFF_POLICY, ...(policyResult.data ?? {}) };
  if (policy.officeOnly && !ipAllowed(sourceIp(event), policy.allowedCidrs)) fail('OFFICE_NETWORK_REQUIRED', 'Connect to your approved office or VPN network.');
  const permanent = parseJson(staff.permissionOverrides);
  const overrides = { ...permanent };
  const activeGrants = [];
  const grants = await listAll<any>(nextToken => client.models.StaffAccessGrant.grantsByStaff({ staffId: staff.id }, { nextToken }));
  for (const grant of grants) {
    if (grant.status !== 'ACTIVE' || Date.parse(grant.expiresAt) <= Date.now() || !Number.isFinite(Date.parse(grant.expiresAt)) || permanent[grant.permission] === false || !JIT_PERMISSIONS.includes(grant.permission)) continue;
    const approval = await client.models.ApprovalRequest.get({ id: grant.id });
    const ap = approval.data;
    if (approval.errors?.length) fail('SECURITY_UNAVAILABLE');
    if (!ap || ap.action !== 'access.grant' || ap.status !== 'APPROVED' || ap.requestedById !== staff.id || ap.decidedById === staff.id || ap.decidedById !== grant.approvedById) continue;
    const approved = parseJson(ap.payload);
    if (approved.permission !== grant.permission || ![15, 30, 60].includes(approved.minutes) || !Number.isFinite(Date.parse(ap.decidedAt)) || Date.parse(grant.expiresAt) > Date.parse(ap.decidedAt) + approved.minutes * 60_000) continue;
    const approver = await client.models.StaffMember.get({ id: grant.approvedById });
    if (approver.errors?.length) fail('SECURITY_UNAVAILABLE');
    const reviewer = approver.data;
    if (!reviewer || reviewer.status !== 'ACTIVE' || !ROLE_PERMISSIONS[reviewer.role as Role] || !can(reviewer.role, grant.permission as Permission, parseJson(reviewer.permissionOverrides))) continue;
    overrides[grant.permission] = true; activeGrants.push(grant);
  }
  return { policy, permanent, overrides, activeGrants };
}

export async function enforceLinkedAccount(client: any, staff: any, action: string, p: any) {
  const targets = new Set<string>();
  if (p.userId) targets.add(p.userId);
  let agreementId = p.agreementId;
  if (p.disputeId) { const row = await client.models.Dispute.get({ id: p.disputeId }); if (row.errors?.length) fail('SECURITY_UNAVAILABLE'); agreementId = row.data?.agreementId; }
  if (p.shipmentId) { const row = await client.models.Shipment.get({ id: p.shipmentId }); if (row.errors?.length) fail('SECURITY_UNAVAILABLE'); agreementId = row.data?.agreementId; }
  if (action.startsWith('risk.')) {
    let exceptionId = p.exceptionId;
    if (p.assessmentId || p.labelId) {
      const model = p.labelId ? 'RiskLabel' : 'RiskAssessment';
      const found = await client.models[model].get({ id: p.labelId ?? p.assessmentId });
      if (found.errors?.length || !found.data) fail('SECURITY_UNAVAILABLE');
      exceptionId = found.data.sourceExceptionId;
    }
    if (exceptionId) {
      const found = await client.models.ExceptionCase.get({ id: exceptionId });
      if (found.errors?.length || !found.data) fail('SECURITY_UNAVAILABLE');
      if (found.data.userId) targets.add(found.data.userId);
      agreementId = found.data.agreementId;
    }
  }
  if (/^ky[cb]\./.test(action) && p.id) {
    const row = await client.models[action.startsWith('kyc.') ? 'IdentityVerification' : 'BusinessVerification'].get({ id: p.id });
    if (row.errors?.length) fail('SECURITY_UNAVAILABLE');
    if (row.data?.userId) targets.add(row.data.userId);
  }
  if (agreementId) {
    const row = await client.models.Agreement.get({ id: agreementId });
    if (row.errors?.length) fail('SECURITY_UNAVAILABLE');
    for (const id of [row.data?.senderId, row.data?.recipientId, row.data?.initiatorId]) if (id) targets.add(id);
  }
  const ownIds = new Set<string>([staff.id, staff.customerUserId].filter(Boolean));
  const ownBanks = new Set<string>(), ownHashes = new Set<string>(), devices = new Set<string>([staff.deviceInstallationHash].filter(Boolean));
  for (const id of ownIds) {
    const user = await client.models.User.get({ id });
    if (user.errors?.length) fail('SECURITY_UNAVAILABLE');
    if (user.data?.deviceInstallationHash) devices.add(user.data.deviceInstallationHash);
    const banks = await listAll<any>(nextToken => client.models.PayoutDestination.payoutDestinationsByUser({ userId: id }, { nextToken }));
    banks.forEach(b => ownBanks.add(`${b.bankCode}:${b.accountNumber}`));
    const ids = await listAll<any>(nextToken => client.models.IdentityVerification.identityVerificationsByUser({ userId: id }, { nextToken }));
    ids.filter(r => r.status === 'VERIFIED').forEach(r => { if (r.canonicalHash) ownHashes.add(r.canonicalHash); });
  }
  for (const id of targets) {
    if (ownIds.has(id)) fail('LINKED_ACCOUNT', 'A different employee must handle this linked account.');
    const user = await client.models.User.get({ id });
    if (user.errors?.length) fail('SECURITY_UNAVAILABLE');
    if (user.data?.deviceInstallationHash && devices.has(user.data.deviceInstallationHash)) fail('LINKED_ACCOUNT', 'A different employee must handle this linked device.');
    const banks = await listAll<any>(nextToken => client.models.PayoutDestination.payoutDestinationsByUser({ userId: id }, { nextToken }));
    if (banks.some(b => ownBanks.has(`${b.bankCode}:${b.accountNumber}`))) fail('LINKED_ACCOUNT', 'A different employee must handle this linked bank account.');
    const ids = await listAll<any>(nextToken => client.models.IdentityVerification.identityVerificationsByUser({ userId: id }, { nextToken }));
    if (ids.some(r => r.status === 'VERIFIED' && r.canonicalHash && ownHashes.has(r.canonicalHash))) fail('LINKED_ACCOUNT', 'A different employee must handle this linked identity.');
  }
}
