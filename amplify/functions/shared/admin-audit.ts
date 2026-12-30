import { Logger } from '@aws-lambda-powertools/logger';
import { fail } from './auth.utils';

const logger = new Logger({ serviceName: 'admin-audit' });

/**
 * Writes one row of the staff audit log (AdminAuditLog). A failed write is never dropped: it is logged as
 * ADMIN_AUDIT_WRITE_FAILED, which raises an alarm (backend.ts, one per staff function that writes audit rows).
 *
 * `required`: what the row records must not happen without it (a change, or a look at customer data). The staff
 * member is refused with AUDIT_FAILED and nothing is done. Use it for every row written before the thing it records.
 * Rows written after the fact can't undo anything; they are logged for the alarm and the action stands.
 */
export async function writeStaffAudit(client: any, row: Record<string, unknown>, options: { required?: boolean; message?: string } = {}): Promise<boolean> {
  let problem: unknown;
  try {
    const written = await client.models.AdminAuditLog.create(row);
    if (written?.data && !written.errors?.length) return true;
    problem = written?.errors ?? 'no row returned';
  } catch (error) {
    problem = error;
  }
  logger.error('ADMIN_AUDIT_WRITE_FAILED', { action: row.action, actorId: row.actorId, targetType: row.targetType ?? null, targetId: row.targetId ?? null,
    required: !!options.required, error: problem instanceof Error ? problem.message : JSON.stringify(problem) });
  if (options.required) fail('AUDIT_FAILED', options.message ?? 'This could not be recorded in the audit log, so nothing was done. Try again.');
  return false;
}

/**
 * Writes one audit row for something a customer or the system did (a WhatsApp link, a service code, an over-limit
 * hold). It never throws: the thing it records has already happened, so a failed write must not undo it or fail the
 * customer's request. The failure is logged as AUDIT_WRITE_FAILED, which raises an alarm (backend.ts, one per function
 * that writes these rows). Returns whether the row was written.
 */
export async function writeAudit(client: any, row: Record<string, unknown>): Promise<boolean> {
  let problem: unknown;
  try {
    const written = await client.models.AdminAuditLog.create(row);
    if (!written?.errors?.length) return true;
    problem = written.errors;
  } catch (error) {
    problem = error;
  }
  logger.error('AUDIT_WRITE_FAILED', { action: row.action, actorId: row.actorId, targetType: row.targetType ?? null, targetId: row.targetId ?? null,
    error: problem instanceof Error ? problem.message : JSON.stringify(problem) });
  return false;
}
