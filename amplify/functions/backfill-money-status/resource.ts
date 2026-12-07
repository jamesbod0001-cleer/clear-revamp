import { defineFunction } from '@aws-amplify/backend';

export const backfillMoneyStatus = defineFunction({
  name: 'backfill-money-status',
  entry: './handler.ts',
  runtime: 24,
  timeoutSeconds: 300,
  memoryMB: 512,
  resourceGroupName: 'data',
});
