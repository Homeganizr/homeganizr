import { useEffect, useId, useRef, useState, type FormEvent, type KeyboardEvent } from "react";
import { useTranslation } from "react-i18next";
import { Button } from "../../components/Button/Button";
import { TextInput } from "../../components/TextInput/TextInput";
import { badLength, cleanName } from "../../places/placeName";
import { refusalOf, useRenamePlace, type Place } from "../../places/queries";
import { PlaceNote, type NameProblem } from "./PlaceNote";
import styles from "./Things.module.css";

type Props = {
  place: Place;
  /** The name of the place it is in ("" for Home, which has no neighbours to clash with). */
  parentName: string;
  say: (text: string) => void;
  onClose: () => void;
};

/**
 * Renaming in place. The draft is this form's own: a live message keeps what was typed. While a new name is being saved
 * the form cannot be typed in, saved again or closed, so what the answer does belongs to the text on screen.
 */
export function RenameForm({ place, parentName, say, onClose }: Props) {
  const { t } = useTranslation();
  const rename = useRenamePlace();
  const busy = useRef(false);
  const noteId = useId();
  const form = useRef<HTMLFormElement>(null);
  const [draft, setDraft] = useState(place.name);
  const [problem, setProblem] = useState<NameProblem | null>(null);
  const [saving, setSaving] = useState(false);
  const field = () => form.current?.querySelector("input");

  useEffect(() => {
    const input = form.current?.querySelector("input");
    input?.focus();
    input?.select();
  }, []);

  function close() {
    if (!busy.current) onClose();
  }

  function submit(event: FormEvent) {
    event.preventDefault();
    if (busy.current) return;
    if (badLength(draft)) {
      setProblem("invalid_name");
      field()?.focus();
      return;
    }
    const name = cleanName(draft);
    if (name === place.name) return close();
    busy.current = true;
    setSaving(true);
    void (async () => {
      let after: "close" | NameProblem;
      try {
        await rename({ placeId: place.id, name });
        say(t("places.renamed", { name }));
        after = "close";
      } catch (error) {
        const reason = refusalOf(error);
        // someone deleted it: the screen follows the list
        after =
          reason === "place_not_found"
            ? "close"
            : reason === "invalid_name" || reason === "place_name_taken"
              ? reason
              : "failed";
      }
      busy.current = false;
      setSaving(false);
      if (after === "close") return close();
      setProblem(after);
      field()?.focus();
    })();
  }

  function onKey(event: KeyboardEvent) {
    if (event.key !== "Escape") return;
    event.stopPropagation();
    close();
  }

  return (
    <form ref={form} className={styles.rename} onSubmit={submit} onKeyDown={onKey} noValidate>
      <div>
        <TextInput
          label={t("places.nameLabel")}
          value={draft}
          autoComplete="off"
          readOnly={saving}
          aria-disabled={saving || undefined}
          aria-invalid={problem ? true : undefined}
          aria-describedby={problem ? noteId : undefined}
          onChange={(event) => {
            if (busy.current) return;
            setDraft(event.target.value);
            setProblem(null);
          }}
        />
        <PlaceNote id={noteId} problem={problem} parent={parentName} />
      </div>
      <span className={styles.keys}>
        <Button type="submit" variant="primary" size="sm" aria-disabled={saving || undefined}>
          {t("places.saveKey")}
        </Button>
        <Button size="sm" onClick={close} aria-disabled={saving || undefined}>
          {t("places.cancelKey")}
        </Button>
      </span>
    </form>
  );
}
