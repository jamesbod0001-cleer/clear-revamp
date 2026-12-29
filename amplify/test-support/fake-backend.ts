// In-memory stand-ins for the data client and Flutterwave, so real handlers can run in tests.

type Row = Record<string, any>;

function matches(row: Row, filter?: Row): boolean {
  if (!filter) return true;
  return Object.entries(filter).every(([field, rule]: [string, any]) => {
    if (field === 'or') return rule.some((f: Row) => matches(row, f));
    if (field === 'and') return rule.every((f: Row) => matches(row, f));
    if (rule?.attributeType === '_null') return row[field] === null;
    if (rule?.attributeExists !== undefined) return (row[field] !== undefined && row[field] !== null) === rule.attributeExists;
    if (rule?.eq !== undefined) return row[field] === rule.eq;
    if (rule?.ne !== undefined) return row[field] !== rule.ne;
    if (rule?.le !== undefined) return row[field] !== undefined && row[field] <= rule.le;
    if (rule?.ge !== undefined) return (row[field] ?? '') >= rule.ge;
    if (rule?.lt !== undefined) return row[field] !== undefined && row[field] !== null && row[field] < rule.lt;
    if (rule?.gt !== undefined) return row[field] !== undefined && row[field] !== null && row[field] > rule.gt;
    if (rule?.beginsWith !== undefined) return typeof row[field] === 'string' && row[field].startsWith(rule.beginsWith);
    if (rule?.contains !== undefined) return Array.isArray(row[field]) || typeof row[field] === 'string' ? row[field].includes(rule.contains) : false;
    if (rule?.between !== undefined) return row[field] >= rule.between[0] && row[field] <= rule.between[1];
    if (rule?.size !== undefined) return true;
    if (field === 'not') return !matches(row, rule);
    // The real data API refuses any other operator (for example `in`) with a validation error, so a condition using
    // one never passes there. Fail loudly here instead of quietly treating it as true.
    throw new Error(`Unsupported filter or condition on ${field}: ${JSON.stringify(rule)}`);
  });
}

export class FakeDb {
  tables = new Map<string, Map<string, Row>>();
  counter = 0;
  table(name: string) {
    if (!this.tables.has(name)) this.tables.set(name, new Map());
    return this.tables.get(name)!;
  }
  rows(name: string) { return [...this.table(name).values()]; }
  seed(name: string, row: Row) { this.table(name).set(row.id ?? row.accountNumber + row.bankCode, row); return row; }

  model(name: string) {
    const key = (r: Row) => r.id ?? (r.accountNumber ? r.accountNumber + r.bankCode : undefined);
    const list = async (args: Row = {}) => ({ data: this.rows(name).filter((r) => matches(r, args.filter)), nextToken: null });
    return new Proxy({
      get: async (id: Row) => ({ data: this.table(name).get(key(id)) ?? null }),
      delete: async (input: Row) => {
        const id = key(input);
        const data = this.table(name).get(id) ?? null;
        this.table(name).delete(id);
        return { data };
      },
      list,
      create: async (input: Row) => {
        // Composite-key models (PayoutDestination) are stored under their natural key, as DynamoDB would.
        const id = key(input) ?? `${name}-${++this.counter}`;
        if (this.table(name).has(id)) return { data: null, errors: [{ errorType: 'ConditionalCheckFailedException' }] };
        const row = { createdAt: new Date().toISOString(), ...input, ...(input.id || !input.accountNumber ? { id } : {}) };
        this.table(name).set(id, row);
        return { data: row };
      },
      update: async (input: Row) => {
        const id = key(input);
        const row = { ...this.table(name).get(id), ...input };
        this.table(name).set(id, row);
        return { data: row };
      },
    } as Row, {
      // Secondary index queries: agreementsByStatus({status}), transactionsByFlutterwaveId({flutterwaveId}) and so on.
      // The options' filter applies after the key, as AppSync applies it.
      get: (target, prop: string) => target[prop] ?? (async (keys: Row, options: Row = {}) => ({
        data: this.rows(name).filter((r) => Object.entries(keys).every(([k, v]) => v !== null && typeof v === 'object' ? matches(r, { [k]: v }) : r[k] === v) && matches(r, options?.filter)),
        nextToken: null,
      })),
    });
  }

  client() {
    const db = this;
    return {
      identityCommit: async (claims: string[], row: Row, fromReview: boolean) => {
        const evidence = db.table('IdentityVerification').get(row.id);
        if (fromReview ? evidence?.status !== 'MANUAL_REVIEW' || evidence?.userId !== row.userId : !!evidence) return false;
        if (claims.some(id => {
          const existing = db.table('IdentityClaim').get(id);
          return existing && existing.userId !== row.userId;
        })) return false;
        for (const id of claims) db.seed('IdentityClaim', { id, userId: row.userId });
        db.seed('IdentityVerification', { ...evidence, ...row, status: 'VERIFIED' });
        return true;
      },
      outflowStore: {
        snapshot: async (id: string) => ({ agreement: { ...db.table('Agreement').get(id) }, payouts: db.rows('Payout').filter(r => r.agreementId === id).map(r => ({ ...r })), refunds: db.rows('Refund').filter(r => r.agreementId === id).map(r => ({ ...r })) }),
        commit: async (model: string, record: Row, snapshot: any) => {
          const a = db.table('Agreement').get(record.agreementId);
          if (!a || a.status !== snapshot.agreement.status || a.settlementRevision !== snapshot.agreement.settlementRevision || db.table(model).has(record.id) || (model === 'Payout' && (a.payoutHold || a.autoReleaseBlocked))) return false;
          if (model === 'Payout' && a.recipientId) { const u = db.table('User').get(a.recipientId); if (!u || ['FROZEN', 'CLOSED'].includes(u.accountStatus) || u.firstPayoutHoldUntil > record.createdAt) return false; }
          if (record.milestoneId) { const m = db.table('Milestone').get(record.milestoneId); if (!m || m.status !== 'PROCESSING_RELEASE' || m.agreementId !== a.id || m.releaseEligibleAt > record.createdAt) return false; }
          db.seed(model, record); db.seed('Agreement', { ...a, settlementRevision: (a.settlementRevision ?? 0) + 1 }); return true;
        },
      },
      referralMoney: {
        award: async (r: Row, a: Row) => {
          const current = db.table('Referral').get(r.id), referee = db.table('User').get(r.refereeId), referrer = db.table('User').get(r.referrerId);
          if (!current || !referee || !referrer) throw new Error('Missing referral account');
          if (current.status !== 'JOINED' || referee.referralRewardedId || r.refereeId === r.referrerId || [a.senderId, a.recipientId].includes(r.referrerId)) return false;
          db.seed('Referral', { ...current, status: 'PAID', qualifyingAgreementId: a.id, qualifyingAmount: a.amount });
          db.seed('User', { ...referee, referralRewardedId: r.id });
          db.seed('User', { ...referrer, referralBalance: (referrer.referralBalance ?? 0) + (r.rewardAmount ?? 1000) });
          return true;
        },
        cashback: async (credit: Row) => {
          const user = db.table('User').get(credit.userId);
          if (!user) throw new Error('Missing cashback account');
          if (db.table('CashbackCredit').has(credit.id)) return false;
          db.seed('CashbackCredit', credit); db.seed('User', { ...user, referralBalance: (user.referralBalance ?? 0) + credit.amount }); return true;
        },
        withdraw: async (w: Row) => {
          const user = db.table('User').get(w.userId);
          if (!user || user.referralBalance !== w.amount || db.table('ReferralWithdrawal').has(w.id)) return false;
          db.seed('ReferralWithdrawal', w); db.seed('User', { ...user, referralBalance: 0 }); return true;
        },
        settle: async (w: Row, succeeded: boolean) => {
          const current = db.table('ReferralWithdrawal').get(w.id), user = db.table('User').get(w.userId);
          if (!current || !user) throw new Error('Missing withdrawal account');
          if (current.status !== 'PENDING') return;
          db.seed('ReferralWithdrawal', { ...current, status: succeeded ? 'SUCCESSFUL' : 'FAILED' });
          if (!succeeded) db.seed('User', { ...user, referralBalance: (user.referralBalance ?? 0) + w.amount });
        },
        bind: async (r: Row) => {
          const user = db.table('User').get(r.refereeId), current = db.table('Referral').get(r.id);
          if (!user || (user.referredByCode && user.referredByCode !== r.code)) throw new Error('Referral already bound');
          if (current) { if (current.code !== r.code) throw new Error('Referral already bound'); return; }
          db.seed('Referral', r); db.seed('User', { ...user, referredByCode: r.code });
        },
      },
      volumeStore: {
        getUser: async (id: string) => structuredClone(db.table('User').get(id) ?? null),
        getLedger: async (id: string) => structuredClone(db.table('VolumeLedger').get(id) ?? null),
        commit: async (changes: any[], payCode?: any) => {
          if (changes.some(c => JSON.stringify(db.table('User').get(c.user.id)) !== JSON.stringify(c.user) || JSON.stringify(db.table('VolumeLedger').get(c.nextLedger.id) ?? null) !== JSON.stringify(c.ledger))) return false;
          if (payCode && JSON.stringify(db.table('VolumeLedger').get(payCode.next.id) ?? null) !== JSON.stringify(payCode.prior)) return false;
          if (changes.some(c => c.day && JSON.stringify(db.table('VolumeLedger').get(c.day.next.id) ?? null) !== JSON.stringify(c.day.prior))) return false;
          if (payCode) db.seed('VolumeLedger', payCode.next);
          for (const c of changes) { db.seed('User', c.nextUser); db.seed('VolumeLedger', c.nextLedger); if (c.day) db.seed('VolumeLedger', c.day.next); }
          return true;
        },
      },
      models: new Proxy({}, { get: (_t, name: string) => db.model(name) }),
      // Generated conditional mutations.
      graphql: async ({ query, variables }: Row) => {
        const name = /update(\w+)\(/.exec(query)![1];
        // Composite-key models (PayoutDestination) are found by their natural key, as in model().
        const id = variables.input.id ?? (variables.input.accountNumber ? variables.input.accountNumber + variables.input.bankCode : undefined);
        const row = db.table(name).get(id);
        const met = !!row && matches(row, variables.condition);
        if (!row || !met) return { errors: [{ errorType: 'ConditionalCheckFailedException' }] };
        db.table(name).set(id, { ...row, ...variables.input });
        return { data: { [`update${name}`]: { ...row, ...variables.input } } };
      },
    };
  }
}

export interface FakeFlutterwave {
  charges: Record<string, Row>;
  transferRecords: Record<string, Row>;
  refundRecords: Record<string, Row>;
  transfers: Row[];
  refunds: Row[];
  transferResponse: () => Response | Promise<Response>;
  accountName: string;
}

const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } });

export function installFlutterwave(overrides: Partial<FakeFlutterwave> = {}): FakeFlutterwave {
  const flw: FakeFlutterwave = {
    charges: {}, transferRecords: {}, refundRecords: {}, transfers: [], refunds: [], accountName: 'Seller Person',
    transferResponse: () => json({ status: 'success', data: { id: 'trf_1' } }),
    ...overrides,
  };
  globalThis.fetch = (async (url: string, init?: RequestInit) => {
    const path = String(url);
    if (path.includes('/token')) return json({ access_token: 'token', expires_in: 600 });
    if (path.includes('/banks/account-resolve')) return json({ status: 'success', data: { account_name: flw.accountName } });
    if (path.includes('/direct-transfers')) {
      flw.transfers.push(JSON.parse(String(init?.body)));
      return flw.transferResponse();
    }
    if (path.endsWith('/refunds')) {
      flw.refunds.push(JSON.parse(String(init?.body)));
      return json({ status: 'success', data: { id: 'rfd_1', status: 'succeeded' } });
    }
    // A transfer looked up by the reference it was sent with.
    if (/\/transfers\?/.test(path)) { const ref = new URL(path).searchParams.get('reference'); return json({ status: 'success', data: Object.values(flw.transferRecords).filter(t => t.reference === ref) }); }
    const transferId = /\/transfers\/([^/?]+)/.exec(path)?.[1];
    if (transferId) return flw.transferRecords[transferId] ? json({ data: flw.transferRecords[transferId] }) : json({}, 404);
    const refundId = /\/refunds\/([^/?]+)/.exec(path)?.[1];
    if (refundId) return flw.refundRecords[refundId] ? json({ data: flw.refundRecords[refundId] }) : json({}, 404);
    if (path.includes('/charges?reference=')) { const ref = new URL(path).searchParams.get('reference'); return json({ data: Object.values(flw.charges).filter(c => c.reference === ref) }); }
    const charge = /\/charges\/([^/?]+)/.exec(path)?.[1];
    if (charge) return flw.charges[charge] ? json({ status: 'success', data: flw.charges[charge] }) : json({ status: 'failed' }, 404);
    return json({ status: 'success', data: [] });
  }) as typeof fetch;
  return flw;
}
