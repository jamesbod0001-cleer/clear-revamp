import { test } from 'node:test';
import assert from 'node:assert/strict';
import { smsConsentEvidence, SMS_CONSENT_VERSION } from './sms-consent';
const now = Date.parse('2026-11-13T06:00:00Z');
const valid = { smsConsentVersion: SMS_CONSENT_VERSION, smsConsentSource: 'cleer-sms-request-dialog', smsConsentAt: new Date(now).toISOString() };
test('SMS consent requires a fresh explicit declaration and current version', () => {
  for (const m of [undefined, {}, {...valid, smsConsentVersion: 'old'}, {...valid, smsConsentSource: 'other'}, {...valid, smsConsentAt: 'invalid'}, {...valid, smsConsentAt: new Date(now-600001).toISOString()}, {...valid, smsConsentAt: new Date(now+60001).toISOString()}]) assert.throws(() => smsConsentEvidence('+14695550123', 'pool', m, now), /SMS_CONSENT_REQUIRED/);
});
test('SMS audit evidence excludes raw destination and unrelated payloads', () => {
  const record = smsConsentEvidence('+14695550123', 'pool', {...valid, code: '123456', email: 'test@example.com'}, now);
  assert.equal(record.consentVersion, SMS_CONSENT_VERSION);
  assert.match(record.subjectHash, /^[a-f0-9]{64}$/);
  assert.notEqual(record.subjectHash, smsConsentEvidence('+14695550123', 'other', valid, now).subjectHash);
  for (const raw of ['+14695550123','123456','test@example.com']) assert.ok(!JSON.stringify(record).includes(raw));
});
