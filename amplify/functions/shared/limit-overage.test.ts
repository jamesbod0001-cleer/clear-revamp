import assert from 'node:assert/strict';
import test from 'node:test';
import { describeLimit, lagosDay, limitOverage } from './limits';

test('Edge-Limit-Mid: the part of a deal over what is left of the limit', () => {
  const today = { dayVolumeDate: lagosDay() };
  // NIN and BVN both verified: ₦200,000 a day, ₦140,000 of it used.
  const both = describeLimit({ kycTier: 'NIN', secondIdAt: '2026-12-01T00:00:00.000Z', dayVolume: 140_000, ...today });
  assert.deepEqual(limitOverage(both, 90_000), { amount: 90_000, fits: 60_000, overBy: 30_000 });
  assert.deepEqual(limitOverage(both, 60_000), { amount: 60_000, fits: 60_000, overBy: 0 });
  // An unverified account must stay below what is left (assertWithinLimit), so the part that fits is a naira less.
  const phone = describeLimit({ kycTier: 'PHONE', dayVolume: 20_000, ...today });
  assert.deepEqual(limitOverage(phone, 45_000), { amount: 45_000, fits: 29_999, overBy: 15_001 });
  // Nothing left: none of it fits.
  const full = describeLimit({ kycTier: 'NIN', dayVolume: 50_000, ...today });
  assert.deepEqual(limitOverage(full, 10_000), { amount: 10_000, fits: 0, overBy: 10_000 });
  // What fits is whole naira.
  assert.deepEqual(limitOverage({ tier: 'NIN', remaining: 1000.5 }, 2000), { amount: 2000, fits: 1000, overBy: 1000 });
});

test('CBN tiers: one number is ₦50,000 a day, both are ₦200,000, and yesterday does not count', () => {
  const today = lagosDay(), yesterday = lagosDay(Date.now() - 86_400_000);
  assert.equal(describeLimit({ kycTier: 'NIN' }).limit, 50_000);
  assert.equal(describeLimit({ kycTier: 'NIN', secondIdAt: '2026-12-01T00:00:00.000Z' }).limit, 200_000);
  assert.equal(describeLimit({ kycTier: 'NIN' }).nextTier, 'BOTH');
  // A second number alone, without a first verified one, is nothing.
  assert.equal(describeLimit({ kycTier: 'PHONE', secondIdAt: '2026-12-01T00:00:00.000Z' }).tier, 'PHONE');
  assert.equal(describeLimit({ kycTier: 'NIN', dayVolume: 50_000, dayVolumeDate: today }).remaining, 0);
  assert.equal(describeLimit({ kycTier: 'NIN', dayVolume: 50_000, dayVolumeDate: yesterday }).remaining, 50_000);
  // The day turns at midnight in Lagos, an hour before midnight UTC.
  assert.equal(lagosDay(Date.parse('2026-12-18T22:59:00Z')), '2026-12-18');
  assert.equal(lagosDay(Date.parse('2026-12-18T23:00:00Z')), '2026-12-19');
});
