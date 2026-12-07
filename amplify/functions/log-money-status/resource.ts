import { defineFunction } from '@aws-amplify/backend';

export const logMoneyStatus = defineFunction({
  name: 'log-money-status',
  entry: './handler.ts',
  runtime: 24,
  resourceGroupName: 'data',
});
