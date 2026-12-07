import { a } from '@aws-amplify/backend';
// Customer/staff clients cannot mutate these records. Access is through checked admin endpoints.
const read = (allow: any) => [allow.group('SUPER_ADMIN').to(['read'])];
export const RiskAssessment = a.model({
  sourceExceptionId: a.id().required(), queueKey: a.string().required(), groupKey: a.string().required(),
  engineVersion: a.string().required(), sourceHash: a.string().required(), mode: a.enum(['SHADOW_RULES']),
  priority: a.integer().required(), band: a.enum(['LOW', 'MEDIUM', 'HIGH']), features: a.json().required(), reasons: a.json().required(), createdAt: a.datetime(),
}).secondaryIndexes(i => [i('queueKey').sortKeys(['createdAt']).queryField('riskAssessmentsByQueue'), i('sourceExceptionId').sortKeys(['createdAt']).queryField('riskAssessmentsByException')])
  .authorization(read).disableOperations(['subscriptions']);
export const RiskLabel = a.model({
  assessmentId: a.id().required(), sourceExceptionId: a.id().required(), reviewedById: a.id().required(),
  resolutionHash: a.string().required(), outcome: a.enum(['CONFIRMED_FRAUD', 'LEGITIMATE', 'INCONCLUSIVE']), evidenceRefs: a.string().array().required(), notes: a.string().required(), createdAt: a.datetime(),
}).secondaryIndexes(i => [i('assessmentId').sortKeys(['createdAt']).queryField('riskLabelsByAssessment')])
  .authorization(read).disableOperations(['subscriptions']);
export const RiskLabelReview = a.model({
  labelId: a.id().required(), reviewedById: a.id().required(), decision: a.enum(['APPROVED', 'REJECTED']), reason: a.string().required(), createdAt: a.datetime(),
}).secondaryIndexes(i => [i('labelId').sortKeys(['createdAt']).queryField('riskReviewsByLabel')])
  .authorization(read).disableOperations(['subscriptions']);
