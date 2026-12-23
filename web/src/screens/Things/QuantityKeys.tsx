import { useEffect, useRef, type KeyboardEvent } from "react";
import { useTranslation } from "react-i18next";
import { Button } from "../../components/Button/Button";
import { useFormat } from "../../i18n/format";
import { quantityLimit, type useCounting } from "../../items/counting";
import styles from "./Items.module.css";

const minusSign = "−";
const plusSign = "+";

type Props = {
  item: { id: string; name: string; quantity?: number };
  /** The read the item came from: the counts are laid over it. */
  data: object | undefined;
  counting: ReturnType<typeof useCounting>;
  say: (text: string) => void;
  /** Whether a press is to be ignored just now. */
  ignore?: () => boolean;
};

/** The "−" and "+" keys of a counted item, with its number; nothing for an item that is not counted. */
export function QuantityKeys({ item, data, counting, say, ignore }: Props) {
  const { t } = useTranslation();
  const format = useFormat();
  // A row that goes while its key is held down hears no release: the run is ended here, so that it is still sent.
  const hold = useRef(counting.hold);
  useEffect(() => {
    hold.current = counting.hold;
  });
  useEffect(() => () => hold.current(item.id, false), [item.id]);
  const quantity = counting.shown(item, data);
  if (quantity === undefined) return null;
  const key = (delta: 1 | -1, label: string, sign: string) => (
    <Button
      size="sm"
      className={styles.key}
      aria-label={label}
      aria-disabled={(delta < 0 ? quantity <= 0 : quantity >= quantityLimit) || undefined}
      data-place-key={delta < 0 ? "minus" : "plus"}
      onClick={() => {
        if (ignore?.()) return;
        const next = counting.press(item, data, delta);
        if (next !== undefined) say(t("items.counted", { name: item.name, quantity: format.number(next) }));
      }}
      onKeyDown={(event: KeyboardEvent) => {
        if (event.repeat && (event.key === "Enter" || event.key === " ")) counting.hold(item.id, true);
      }}
      onKeyUp={() => counting.hold(item.id, false)}
      onBlur={() => counting.hold(item.id, false)}
    >
      {sign}
    </Button>
  );
  return (
    <span className={styles.quantity} role="group" aria-label={t("items.quantityOf", { name: item.name })}>
      {key(-1, t("items.fewer", { name: item.name }), minusSign)}
      <span className={styles.number}>{format.number(quantity)}</span>
      {key(1, t("items.more", { name: item.name }), plusSign)}
    </span>
  );
}
