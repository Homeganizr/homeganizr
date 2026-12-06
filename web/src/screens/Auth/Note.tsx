import { useId, useRef, useState, type ReactNode } from "react";
import { useLanguage, type Language } from "../../i18n";
import styles from "./Auth.module.css";

type Stored<T> = { id: number; value: T; language?: Language };

/**
 * The one note a form shows above its fields. What is kept is a plain description of the note, never its words: the
 * screen turns it into text when it draws it, so it follows a change of language. The one exception is a sentence the
 * server wrote (`inLanguage`): it cannot be asked again in another language, so it is dropped when the language changes.
 * Each `show` is a new note, even when the same: the screen redraws it, so that a reader announces it again.
 */
export function useNote<T extends { field?: string }>() {
  const language = useLanguage();
  const noteId = useId();
  const count = useRef(0);
  const [stored, setStored] = useState<Stored<T> | null>(null);
  const current = stored && (stored.language === undefined || stored.language === language) ? stored : null;
  const note = current?.value ?? null;

  return {
    note,
    noteKey: current?.id,
    noteId,
    /** `inLanguage`: the note carries a sentence written for the language in use now. */
    show(value: T, options?: { inLanguage?: boolean }) {
      count.current += 1;
      setStored({ id: count.current, value, language: options?.inLanguage ? language : undefined });
    },
    clear: () => setStored(null),
    /** What the field a note is about carries, so that its reason is read with it. */
    about: (field: string) => (note?.field === field ? { "aria-invalid": true, "aria-describedby": noteId } : {}),
  };
}

/**
 * Where the note is announced, as an alert: every note on these screens is a refusal or a missing field. It is always in
 * the page, empty, so that a reader is already listening when it fills.
 */
export function NoteRegion({ noteKey, noteId, children }: { noteKey?: number; noteId: string; children?: ReactNode }) {
  return (
    <div role="alert" className={styles.live}>
      {children ? (
        <p key={noteKey} id={noteId} className={styles.notice}>
          {children}
        </p>
      ) : null}
    </div>
  );
}
