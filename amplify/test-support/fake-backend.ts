// In-memory stand-ins for the data client and Flutterwave, so real handlers can run in tests.

type Row = Record<string, any>;

function matches(row: Row, filter?: Row): boolean {
  if (!filter) return true;
  return Object.entries(filter).every(([field, rule]: [string, any]) => {
    if (field === 'or') return rule.some((f: Row) => matches(row, f));
    if (field === 'and') return rule.every((f: Row) => matches(row, f));
    if (rule?.attributeExists !== undefined) return (row[field] !== undefined && row[field] !== null) === rule.attributeExists;
    if (rule?.eq !== undefined) return row[field] === rule.eq;
    if (rule?.ne !== undefined) return row[field] !== rule.ne;
    if (rule?.ge !== undefined) return (row[field] ?? '') >= rule.ge;
    return true;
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
      list,
      create: async (input: Row) => {
        const id = input.id ?? `${name}-${++this.counter}`;
        if (this.table(name).has(id)) return { data: null, errors: [{ errorType: 'ConditionalCheckFailedException' }] };
        const row = { createdAt: new Date().toISOString(), ...input, id };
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
      get: (target, prop: string) => target[prop] ?? (async (keys: Row) => ({
        data: this.rows(name).filter((r) => Object.entries(keys).every(([k, v]) => typeof v === 'object' || r[k] === v)),
        nextToken: null,
      })),
    });
  }

  client() {
    const db = this;
    return {
      models: new Proxy({}, { get: (_t, name: string) => db.model(name) }),
      // Generated conditional mutations.
      graphql: async ({ query, variables }: Row) => {
        const name = /update(\w+)\(/.exec(query)![1];
        const row = db.table(name).get(variables.input.id);
        const met = !!row && matches(row, variables.condition);
        if (!row || !met) return { errors: [{ errorType: 'ConditionalCheckFailedException' }] };
        db.table(name).set(variables.input.id, { ...row, ...variables.input });
        return { data: { [`update${name}`]: { ...row, ...variables.input } } };
      },
    };
  }
}

export interface FakeFlutterwave {
  charges: Record<string, Row>;
  transfers: Row[];
  refunds: Row[];
  transferResponse: () => Response | Promise<Response>;
  accountName: string;
}

const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } });

export function installFlutterwave(overrides: Partial<FakeFlutterwave> = {}): FakeFlutterwave {
  const flw: FakeFlutterwave = {
    charges: {}, transfers: [], refunds: [], accountName: 'Seller Person',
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
    const charge = /\/charges\/([^/?]+)/.exec(path)?.[1];
    if (charge) return flw.charges[charge] ? json({ status: 'success', data: flw.charges[charge] }) : json({ status: 'failed' }, 404);
    return json({ status: 'success', data: [] });
  }) as typeof fetch;
  return flw;
}
