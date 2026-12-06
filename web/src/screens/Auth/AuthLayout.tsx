import { useId, type ReactNode } from "react";
import { useTranslation } from "react-i18next";
import { LanguageControl } from "../../shell/LanguageControl";
import { Label } from "../../components/Type/Type";
import styles from "./Auth.module.css";

/** Where the stars sit, as percentages of the stage. Decoration only. */
const stars = [
  [4, 6], [9, 30], [15, 12], [3, 52], [11, 64], [24, 3], [40, 2], [62, 3], [78, 4], [88, 14], [95, 34], [91, 58], [97, 8], [85, 68],
] as const;

/** Rows of the sun, as [x, y, width] on a 32 by 14 grid of pixels. */
const sun = [
  [12, 0, 8], [9, 1, 14], [7, 2, 18], [6, 3, 20], [5, 4, 22], [4, 5, 24], [3, 6, 26], [2, 7, 28], [2, 8, 28], [1, 10, 30], [0, 13, 32],
] as const;

/**
 * The stage and the panel shared by the screens a person sees before they are signed in (sign in, create a household).
 * `compact` shrinks the stage to a strip on the phone so that the form reaches the first screen; from 640px it is the same.
 * The panel starts with the language keys, unless `compact`: that screen carries its own language line in the form, so
 * nothing sits over the stage.
 */
export function AuthLayout({ compact, children }: { compact?: boolean; children: ReactNode }) {
  const { t } = useTranslation();
  const sunGradient = useId();
  return (
    <div className={[styles.signin, compact && styles.compact].filter(Boolean).join(" ")}>
      <header className={styles.stage}>
        <div className={styles.stars} aria-hidden="true">
          {stars.map(([left, top]) => (
            <i key={`${left}-${top}`} style={{ left: `${left}%`, top: `${top}%` }} />
          ))}
        </div>
        <Label as="p" className={styles.eyebrow}>
          {t("screens.signIn.eyebrow")}
        </Label>
        <p className={styles.logo}>
          HOME<b>GANIZR</b>
        </p>
        <p className={styles.tag}>{t("screens.signIn.tagline")}</p>
        <div className={styles.horizon} aria-hidden="true">
          <svg className={styles.sun} viewBox="0 0 32 14" width="190" height="83">
            <defs>
              <linearGradient id={sunGradient} x1="0" y1="0" x2="0" y2="1">
                <stop offset="0" className={styles.sunTop} />
                <stop offset="1" className={styles.sunBottom} />
              </linearGradient>
            </defs>
            <g fill={`url(#${sunGradient})`}>
              {sun.map(([x, y, width]) => (
                <rect key={y} x={x} y={y} width={width} height="1" />
              ))}
            </g>
          </svg>
          <div className={styles.floor} />
        </div>
      </header>

      <main className={styles.panel}>
        {compact ? null : (
          <div className={styles.lang}>
            <LanguageControl size="sm" />
          </div>
        )}
        {children}
      </main>
    </div>
  );
}

export { styles as authStyles };
