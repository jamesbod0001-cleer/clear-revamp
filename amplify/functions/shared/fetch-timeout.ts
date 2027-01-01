/**
 * True when a fetch was cut off by its `signal: AbortSignal.timeout(ms)` (or otherwise aborted). For a call that moves
 * money this never means "it failed": the provider may have acted before the answer was lost.
 */
export const isTimeout = (e: unknown): boolean => {
  const name = (e as { name?: unknown } | null)?.name;
  return name === 'TimeoutError' || name === 'AbortError';
};

/** Texts and calls wait 6 s, as Termii (termii-sms.ts): sign-up codes are sent from a 15 s Cognito trigger. */
export const MESSAGING_TIMEOUT_MS = 6_000;
