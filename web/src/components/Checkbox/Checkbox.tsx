import type { InputHTMLAttributes } from "react";
import type { PreviewState } from "../preview";
import styles from "./Checkbox.module.css";

export type CheckboxProps = Omit<InputHTMLAttributes<HTMLInputElement>, "type" | "children"> & {
  /** The accessible name, for example "Done: Water the plants". Read by screen readers, not shown. */
  label: string;
  previewState?: PreviewState;
};

/**
 * The complete control: a raised square key. Done means it stays pressed in and lit.
 * A real checkbox underneath, so keyboard and assistive technology work natively.
 */
export function Checkbox({ label, previewState, tabIndex, ...rest }: CheckboxProps) {
  return (
    <label className={styles.check} data-preview={previewState}>
      <input className={styles.input} type="checkbox" tabIndex={previewState ? -1 : tabIndex} {...rest} />
      <span className={styles.box} aria-hidden="true" />
      <span className="sr-only">{label}</span>
    </label>
  );
}
