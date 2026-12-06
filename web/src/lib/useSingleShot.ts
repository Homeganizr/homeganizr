import { useCallback, useRef } from "react";

/**
 * One press, one request. Returns `once(work)`: it runs `work` unless an earlier call is still running, and ignores the
 * call then. The guard is a ref, set at once and cleared when `work` settles, because a pending flag read from render
 * state is still false when the second press of a double click arrives.
 */
export function useSingleShot() {
  const running = useRef(false);
  return useCallback(async (work: () => Promise<void>) => {
    if (running.current) return;
    running.current = true;
    try {
      await work();
    } finally {
      running.current = false;
    }
  }, []);
}
