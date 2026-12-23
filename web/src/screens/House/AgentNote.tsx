import shared from "./ListPanel.module.css";

/** A plain note, in the existing note style. The wrapper is always in the page, so a reader is listening when it fills. */
export function AgentNote({ id, text }: { id?: string; text: string | null }) {
  return (
    <div role="status" aria-live="polite">
      {text ? (
        <p id={id} className={shared.fieldNote}>
          {text}
        </p>
      ) : null}
    </div>
  );
}
