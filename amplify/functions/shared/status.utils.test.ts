import test from 'node:test';
import assert from 'node:assert/strict';
import { logStatusChange } from './status.utils';

test('status history writes fail if AppSync returns no created row', async () => {
  const client = {
    models: {
      StatusHistory: {
        create: async () => ({ data: null }),
      },
    },
  };

  await assert.rejects(
    logStatusChange(client, 'agreement-1', 'AGREEMENT', 'CORE_STATUS', 'FUNDED', 'RELEASED', 'admin-1', ['buyer-1']),
    /Failed to create StatusHistory record/,
  );
});

test('status history writes surface AppSync errors', async () => {
  const client = {
    models: {
      StatusHistory: {
        create: async () => ({ data: null, errors: [{ message: 'write denied' }] }),
      },
    },
  };

  await assert.rejects(
    logStatusChange(client, 'agreement-1', 'AGREEMENT', 'CORE_STATUS', 'FUNDED', 'RELEASED', 'admin-1', ['buyer-1']),
    /Failed to create StatusHistory record/,
  );
});
