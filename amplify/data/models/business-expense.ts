import { a } from '@aws-amplify/backend';

export const BusinessExpense = a.model({
  ownerId: a.id().required(),
  spentOn: a.date().required(),
  amountKobo: a.integer().required(),
  description: a.string().required(),
}).secondaryIndexes(index => [
  index('ownerId').sortKeys(['spentOn']).queryField('businessExpensesByOwner'),
]).authorization(allow => [
  allow.ownerDefinedIn('ownerId').identityClaim('sub').to(['read']),
]).disableOperations(['subscriptions']);
