import { useEffect, useId, useRef, useState } from "react";
import { useTranslation } from "react-i18next";
import { Button } from "../../components/Button/Button";
import { Dialog } from "../../components/Dialog/Dialog";
import type { Place } from "../../places/queries";
import { chainOf, homeOf } from "../../places/tree";
import { pathSeparator, PlacePicker } from "../Things/PlacePicker";
import styles from "./PlaceField.module.css";

type Props = {
  id: string;
  places: Place[];
  /** The chosen place's id, or "" for no place. */
  value: string;
  /** A save is on its way: the key shows it and opens nothing. */
  busy: boolean;
  describedBy?: string;
  onChange: (placeId: string) => void;
};

/**
 * Where a task is: a key showing the chosen place's path, which opens the place picker in a dialog. Home stands for no
 * place. The dialog is outside the editor's form in the page, so nothing in it submits the task.
 */
export function PlaceField({ id, places, value, busy, describedBy, onChange }: Props) {
  const { t } = useTranslation();
  const labelId = useId();
  const valueId = useId();
  const home = homeOf(places)!;
  const [open, setOpen] = useState(false);
  const key = useRef<HTMLButtonElement>(null);
  // Focus returns to the key once the dialog has gone (a click does not focus a button in every browser).
  const back = useRef(false);
  useEffect(() => {
    if (open || !back.current) return;
    back.current = false;
    key.current?.focus();
  }, [open]);
  const close = () => {
    back.current = true;
    setOpen(false);
  };
  const path = chainOf(places, value)
    .map((place) => place.name)
    .join(pathSeparator);

  return (
    <>
      <span className={styles.label} id={labelId}>
        {t("screens.editor.place")}
      </span>
      <Button
        ref={key}
        id={id}
        block
        className={styles.key}
        aria-labelledby={`${labelId} ${valueId}`}
        aria-haspopup="dialog"
        aria-describedby={describedBy}
        aria-disabled={busy || undefined}
        onClick={() => {
          if (!busy) setOpen(true);
        }}
      >
        <span id={valueId} className={styles.value}>
          {path || t("chip.noPlace")}
        </span>
      </Button>
      <Dialog sheet open={open} onClose={close} barLabel={t("picker.chooseTitle")} title={t("picker.chooseTitle")}>
        <PlacePicker
          places={places}
          start={value || home.id}
          confirmLabel={(here) => (here.id === home.id ? t("chip.noPlace") : t("picker.chooseHere"))}
          onCancel={close}
          onConfirm={(to) => {
            onChange(to.id === home.id ? "" : to.id);
            close();
          }}
        />
      </Dialog>
    </>
  );
}
