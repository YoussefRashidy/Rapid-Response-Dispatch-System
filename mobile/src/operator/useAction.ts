import { useState } from 'react';
import { ApiError } from '@dispatch/shared';

/** Runs one action at a time and keeps its error for the screen. */
export function useAction() {
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function run(action: () => Promise<void>) {
    setBusy(true);
    setError(null);
    try {
      await action();
    } catch (failure) {
      if (!(failure instanceof ApiError)) throw failure;
      setError(failure.status === 0 ? 'No answer from the server. Please try again.' : failure.message);
    } finally {
      setBusy(false);
    }
  }
  return { busy, error, setError, run };
}
