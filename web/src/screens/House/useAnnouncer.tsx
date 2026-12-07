import { useCallback, useEffect, useRef, useState, type ReactNode } from "react";

/**
 * A polite announcement, for what changed without the person moving focus ("Kitchen added."). Returns `say` and the
 * region to draw once on the screen. The region is emptied first, so that the same sentence said twice is read twice.
 *
 * `scope` names what the announcements belong to (Now passes the session epoch): when it changes, the region is empty
 * at once and an announcement still waiting is never made, so nothing said in one scope is heard in the next.
 */
export function useAnnouncer(scope: unknown = null): { say: (text: string) => void; clear: () => void; region: ReactNode } {
  const [said, setSaid] = useState<{ scope: unknown; text: string }>({ scope, text: "" });
  const timer = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);
  const scopeNow = useRef(scope);
  useEffect(() => () => clearTimeout(timer.current), []);
  useEffect(() => {
    if (scopeNow.current === scope) return;
    scopeNow.current = scope;
    clearTimeout(timer.current);
  }, [scope]);
  const say = useCallback((next: string) => {
    clearTimeout(timer.current);
    const at = scopeNow.current;
    setSaid({ scope: at, text: "" });
    timer.current = setTimeout(() => {
      if (scopeNow.current === at) setSaid({ scope: at, text: next });
    }, 40);
  }, []);
  /** Empties the region, so that what was said leaves no trace (a discarded task's name, once its Undo is over). */
  const clear = useCallback(() => {
    clearTimeout(timer.current);
    setSaid({ scope: scopeNow.current, text: "" });
  }, []);
  return {
    say,
    clear,
    region: (
      <div className="sr-only" role="status" aria-live="polite" aria-atomic="true">
        {said.scope === scope ? said.text : ""}
      </div>
    ),
  };
}
