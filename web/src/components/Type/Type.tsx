import type { ElementType, ReactNode, Ref } from "react";
import styles from "./Type.module.css";

type Tint = "cyan" | "yellow" | "magenta";

export type HeadingProps = {
  /** Visual size. */
  look: "mega" | "h1" | "h2" | "h3";
  /** The element to render; defaults to the matching heading level. */
  as?: ElementType;
  tint?: Tint;
  id?: string;
  className?: string;
  ref?: Ref<HTMLHeadingElement>;
  /** -1 makes the heading something a script can move focus to (a jump to a date), and no stop in the tab order. */
  tabIndex?: number;
  /** Names the heading by other text too (its date under it), when its own text alone does not say enough. */
  "aria-labelledby"?: string;
  children: ReactNode;
};

const defaultTag = { mega: "h1", h1: "h1", h2: "h2", h3: "h3" } as const;

/** Bungee headings. The visual size is separate from the heading level. */
export function Heading({ look, as, tint, className, ...rest }: HeadingProps) {
  const Tag = as ?? defaultTag[look];
  return <Tag className={[styles[look], tint && styles[tint], className].filter(Boolean).join(" ")} {...rest} />;
}

export type LabelProps = { as?: ElementType; tint?: Tint; className?: string; id?: string; children: ReactNode };

/** Small Silkscreen cabinet label. */
export function Label({ as, tint, className, ...rest }: LabelProps) {
  const Tag = as ?? "span";
  return <Tag className={[styles.label, tint && styles[tint], className].filter(Boolean).join(" ")} {...rest} />;
}

/** The HOMEGANIZR wordmark. */
export function Logo({ className }: { className?: string }) {
  return (
    <span className={[styles.logo, className].filter(Boolean).join(" ")}>
      HOME<b>GANIZR</b>
    </span>
  );
}
