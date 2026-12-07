import styles from "./EditorScreen.module.css";

/**
 * The plain note under a field (or by the save key). The wrapper is always in the page, so that a reader is listening
 * when it fills; the note itself comes and goes.
 */
export function EditorNote({ id, text }: { id: string; text: string | null | undefined }) {
  return (
    <div className={styles.noteSlot} role="status" aria-live="polite">
      {text ? (
        <p id={id} className={styles.note}>
          {text}
        </p>
      ) : null}
    </div>
  );
}
