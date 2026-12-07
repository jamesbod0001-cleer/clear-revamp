import { createHash } from 'node:crypto';
import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../../test-support/fake-backend';
import { scoreRiskCase, assessRiskCase, labelRiskOutcome, reviewRiskLabel, buildRiskDataset, riskResolutionHash, RISK_ENGINE_VERSION } from './risk-learning';
const observed = new Date(Date.now() - 86400000), labelled = new Date(Date.now() - 3600000).toISOString(), reviewed = new Date(Date.now() - 600000).toISOString();
function seed() {
  const db = new FakeDb();
  db.seed('ExceptionCase', { id:'case', kind:'ACCOUNT_TAKEOVER', severity:'HIGH', status:'OPEN', createdAt:observed.toISOString(), userId:'customer', summary:'Private person and bank details' });
  return db;
}
test('shadow scoring is explainable priority, not a fraud probability, and excludes personal attributes', () => {
  const result = scoreRiskCase({id:'e', kind:'CHARGEBACK', severity:'HIGH', status:'OPEN', createdAt:observed.toISOString(), email:'private@example.com', accountNumber:'0123456789'});
  assert.equal(result.mode, 'SHADOW_RULES');
  assert.ok(result.reasons.every(r=>typeof r.explanation==='string'));
  assert.doesNotMatch(JSON.stringify(result), /private@example|0123456789|probability/);
  assert.throws(()=>scoreRiskCase({id:'e',kind:'OTHER'}), /INVALID_RISK_CASE/);
});
test('assessment recording is immutable/idempotent and never changes case, account or money records', async () => {
  const db=seed(), client=db.client();
  const results=await Promise.all([assessRiskCase(client,'case',observed),assessRiskCase(client,'case',observed)]);
  assert.equal(results[0].id,results[1].id); assert.equal(db.rows('RiskAssessment').length,1);
  assert.equal(db.rows('ExceptionCase')[0].status,'OPEN');
  for(const name of ['User','Transaction','Payout','Refund','RiskLabel'])assert.equal(db.rows(name).length,0);
  assert.equal(results[0].groupKey.length,64);
});
test('outcomes require resolution and evidence, cannot be self-labelled, and repeated submissions do not duplicate', async () => {
  const db=seed(), client=db.client(); const a=await assessRiskCase(client,'case',observed);
  const p={assessmentId:a.id,outcome:'CONFIRMED_FRAUD',notes:'Provider case and identity evidence reviewed.',evidenceRefs:['provider-case-42']};
  await assert.rejects(labelRiskOutcome(client,'staff',p),/CASE_NOT_RESOLVED/);
  db.table('ExceptionCase').get('case')!.status='RESOLVED';
  await assert.rejects(labelRiskOutcome(client,'customer',p),/LINKED_ACCOUNT/);
  await assert.rejects(labelRiskOutcome(client,'staff',{...p,evidenceRefs:[]}),/EVIDENCE_REQUIRED/);
  const first=await labelRiskOutcome(client,'staff',p), retry=await labelRiskOutcome(client,'staff',p);
  assert.equal(first.id,retry.id); assert.equal(db.rows('RiskLabel').length,1);
  await assert.rejects(reviewRiskLabel(client,'staff',{labelId:first.id,decision:'APPROVED',reason:'Independently checked the supplied evidence.'}),/INDEPENDENT_REVIEW_REQUIRED/);
  await reviewRiskLabel(client,'reviewer',{labelId:first.id,decision:'APPROVED',reason:'Independently checked the supplied evidence.'});
  assert.equal(db.rows('RiskLabelReview').length,1);
  db.table('ExceptionCase').get('case')!.resolution='The evidence and resolution were corrected.';
  await assert.rejects(reviewRiskLabel(client,'other',{labelId:first.id,decision:'APPROVED',reason:'Independently checked the supplied evidence.'}),/OUTCOME_STALE/);
});
function fixture() {
 const source={id:'e',kind:'NAME_MISMATCH',status:'RESOLVED',resolution:'Identity and provider evidence reviewed.'};
 const a={id:'a',sourceExceptionId:'e',mode:'SHADOW_RULES',engineVersion:RISK_ENGINE_VERSION,groupKey:createHash('sha256').update('risk-group:e').digest('hex'),createdAt:observed.toISOString(),features:{kind:'NAME_MISMATCH',severity:'MEDIUM',status:'OPEN',ageHours:2,email:'do-not-export'}};
 const l={id:'l',assessmentId:'a',sourceExceptionId:'e',reviewedById:'author',resolutionHash:riskResolutionHash(source),outcome:'LEGITIMATE',createdAt:labelled,notes:'private notes',evidenceRefs:['private-evidence']};
 const r={id:'r',labelId:'l',reviewedById:'reviewer',decision:'APPROVED',createdAt:reviewed};
 return {a,l,r,source};
}
test('dataset includes only independently approved outcomes and exports no free text/identifiers', () => {
 const {a,l,r,source}=fixture();
 assert.equal(buildRiskDataset([a],[l],[],[source]).length,0);
 assert.equal(buildRiskDataset([a],[l],[{...r,reviewedById:'author'}],[source]).length,0);
 const result=buildRiskDataset([a],[l],[r],[source]); assert.equal(result.length,1); assert.equal(result[0].target,0);
 assert.doesNotMatch(JSON.stringify(result),/do-not-export|private notes|private-evidence|reviewer|author/);
});
test('post-outcome, ambiguous, rejected, malformed and superseded labels are excluded', () => {
 const {a,l,r,source}=fixture();
 assert.equal(buildRiskDataset([a],[l],[r],[{...source,status:'OPEN'}]).length,0);
 assert.equal(buildRiskDataset([a],[l],[r],[{...source,resolution:'Case outcome corrected after review.'}]).length,0);
 for(const bad of [{...a,createdAt:reviewed},{...a,features:'broken-json'},{...a,features:{...a.features,status:'RESOLVED'}}])assert.equal(buildRiskDataset([bad],[l],[r],[source]).length,0);
 assert.equal(buildRiskDataset([a],[l],[r,{...r,id:'r2',reviewedById:'other',decision:'REJECTED'}],[source]).length,0);
 assert.equal(buildRiskDataset([a],[l,{...l,id:'new',outcome:'INCONCLUSIVE',createdAt:reviewed}],[r],[source]).length,0);
 assert.equal(buildRiskDataset([a],[l,{...l,id:'conflict',outcome:'CONFIRMED_FRAUD'}],[r],[source]).length,0);
});
