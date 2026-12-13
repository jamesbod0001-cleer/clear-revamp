import assert from 'node:assert/strict';
import test from 'node:test';
import { describeLimit, limitOverage } from './limits';

test('Edge-Limit-Mid: the part of a deal over what is left of the limit', () => {
  const nin = describeLimit({ kycTier: 'NIN', lifetimeVolume: 700_000 });
  assert.deepEqual(limitOverage(nin, 450_000), { amount: 450_000, fits: 300_000, overBy: 150_000 });
  assert.deepEqual(limitOverage(nin, 300_000), { amount: 300_000, fits: 300_000, overBy: 0 });
  // An unverified account must stay below what is left (assertWithinLimit), so the part that fits is a naira less.
  const phone = describeLimit({ kycTier: 'PHONE', lifetimeVolume: 20_000 });
  assert.deepEqual(limitOverage(phone, 45_000), { amount: 45_000, fits: 29_999, overBy: 15_001 });
  // Nothing left: none of it fits.
  const full = describeLimit({ kycTier: 'NIN', lifetimeVolume: 1_000_000 });
  assert.deepEqual(limitOverage(full, 10_000), { amount: 10_000, fits: 0, overBy: 10_000 });
  // What fits is whole naira.
  assert.deepEqual(limitOverage({ tier: 'NIN', remaining: 1000.5 }, 2000), { amount: 2000, fits: 1000, overBy: 1000 });
});
