import type { CSSProperties } from "react";
import type { PreviewState } from "../preview";
import styles from "./OptionCards.module.css";

export type OptionCard = {
  value: string;
  /** The name of the choice. */
  title: string;
  /** One line saying what choosing it means. */
  text: string;
  /** Forces a visual state; for the component sheet only. */
  previewState?: PreviewState;
};

export type OptionCardsProps = {
  /** Names the group for assistive technology; it is not drawn. */
  legend: string;
  name: string;
  options: OptionCard[];
  value: string;
  onChange: (value: string) => void;
  /** Busy while a request about it is awaited: the choice cannot change (aria-disabled, still focusable). */
  busy?: boolean;
  /**
   * Pressing the card that is already chosen calls `onChange` too (off by default: a choice that is not changed is
   * not announced). For a choice whose press means something even when it changes nothing.
   */
  reselect?: boolean;
};

/**
 * Cards to choose one thing from (`onChange` is called when the choice changes; with `reselect`, also when the chosen card is pressed again), each with a lamp, a title and a line of explanation (the mockup's `optcard`). A radio
 * group: arrow keys move the choice. The chosen card is latched down and lit.
 */
export function OptionCards({ legend, name, options, value, onChange, busy, reselect }: OptionCardsProps) {
  return (
    <fieldset className={styles.group}>
      <legend className="sr-only">{legend}</legend>
      <div className={styles.grid} style={{ "--option-columns": options.length } as CSSProperties}>
        {options.map((option) => (
          <label key={option.value} className={styles.card} data-preview={option.previewState}>
            <input
              type="radio"
              name={name}
              value={option.value}
              checked={value === option.value}
              aria-disabled={busy || undefined}
              tabIndex={option.previewState ? -1 : undefined}
              onChange={() => {
                if (!busy) onChange(option.value);
              }}
              // With `reselect`, pressing the chosen card is a choice too: it changes nothing now, and the owner of
              // the value can tell it was meant (onChange alone is silent for it).
              onClick={() => {
                if (reselect && !busy && option.value === value) onChange(option.value);
              }}
            />
            <span className={styles.face}>
              <span className={styles.lamp} aria-hidden="true" />
              <span className={styles.title}>{option.title}</span>
              <span className={styles.text}>{option.text}</span>
            </span>
          </label>
        ))}
      </div>
    </fieldset>
  );
}
