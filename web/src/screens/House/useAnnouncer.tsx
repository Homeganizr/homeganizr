import { useCallback, useEffect, useRef, useState, type ReactNode } from "react";

/**
 * A polite announcement, for what changed without the person moving focus ("Kitchen added."). Returns `say` and the
 * region to draw once on the screen. The region is emptied first, so that the same sentence said twice is read twice.
 */
export function useAnnouncer(): { say: (text: string) => void; clear: () => void; region: ReactNode } {
  const [text, setText] = useState("");
  const timer = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);
  useEffect(() => () => clearTimeout(timer.current), []);
  const say = useCallback((next: string) => {
    clearTimeout(timer.current);
    setText("");
    timer.current = setTimeout(() => setText(next), 40);
  }, []);
  /** Empties the region, so that what was said leaves no trace (a discarded task's name, once its Undo is over). */
  const clear = useCallback(() => {
    clearTimeout(timer.current);
    setText("");
  }, []);
  return {
    say,
    clear,
    region: (
      <div className="sr-only" role="status" aria-live="polite" aria-atomic="true">
        {text}
      </div>
    ),
  };
}
