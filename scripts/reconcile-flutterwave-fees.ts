/**
 * Read-only comparison of normalized exports.
 * npx tsx scripts/reconcile-flutterwave-fees.ts <cleer.json> <flutterwave.json>
 * Each file contains [{ chargeId, currency, grossKobo, feeKobo, netKobo }].
 * Use the settled charge's original currency and integer minor units in both exports.
 */
import { readFileSync } from 'node:fs';

type Charge = { chargeId: string; currency: string; grossKobo: number; feeKobo: number; netKobo: number };

function readCharges(path: string) {
  const rows = JSON.parse(readFileSync(path, 'utf8'));
  if (!Array.isArray(rows)) throw new Error('Expected an array of normalized charge rows');
  const charges = new Map<string, Charge>();
  for (const row of rows) {
    if (!row || typeof row.chargeId !== 'string' || !row.chargeId.trim() || typeof row.currency !== 'string' || !/^[A-Z]{3}$/.test(row.currency) ||
        ![row.grossKobo, row.feeKobo, row.netKobo].every(n => Number.isSafeInteger(n) && n >= 0)) {
      throw new Error('Invalid charge ID, currency, or minor-unit amount');
    }
    if (charges.has(row.chargeId)) throw new Error('Duplicate charge ID in export');
    charges.set(row.chargeId, row);
  }
  return charges;
}

const [cleerPath, providerPath] = process.argv.slice(2);
if (!cleerPath || !providerPath) throw new Error('Usage: reconcile-flutterwave-fees.ts <cleer.json> <flutterwave.json>');
const cleer = readCharges(cleerPath), provider = readCharges(providerPath);
const differences = [];
for (const chargeId of new Set([...cleer.keys(), ...provider.keys()])) {
  const local = cleer.get(chargeId), settled = provider.get(chargeId);
  if (!local || !settled) {
    differences.push({ chargeId, reason: local ? 'MISSING_PROVIDER' : 'MISSING_CLEER' });
    continue;
  }
  const fields = (['currency', 'grossKobo', 'feeKobo', 'netKobo'] as const).filter(key => local[key] !== settled[key]);
  if (fields.length) differences.push({ chargeId, fields, cleer: local, flutterwave: settled });
}
console.log(JSON.stringify({ cleerRows: cleer.size, providerRows: provider.size, differences }, null, 2));
if (differences.length) process.exitCode = 2;
