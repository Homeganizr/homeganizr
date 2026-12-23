import { useId, useRef, useState, type FormEvent, type RefObject } from "react";
import { useTranslation } from "react-i18next";
import { Button } from "../../components/Button/Button";
import { TextInput } from "../../components/TextInput/TextInput";
import { badLength, cleanName } from "../../places/placeName";
import { refusalOf, useAddPlace, type Place } from "../../places/queries";
import { PlaceNote, type NameProblem } from "./PlaceNote";
import styles from "./Things.module.css";

type Props = {
  parent: Place;
  label: string;
  placeholder: string;
  say: (text: string) => void;
  onAdded: () => void;
  formRef: RefObject<HTMLFormElement | null>;
};

const refused: readonly string[] = [
  "invalid_name",
  "place_name_taken",
  "too_many_places",
  "place_too_deep",
  "parent_not_found",
];

/** Adds a place inside `parent`. While an add is on its way the field and key are busy: one press, one request. */
export function AddPlaceForm({ parent, label, placeholder, say, onAdded, formRef }: Props) {
  const { t } = useTranslation();
  const add = useAddPlace();
  const busy = useRef(false);
  const noteId = useId();
  const [name, setName] = useState("");
  const [problem, setProblem] = useState<NameProblem | null>(null);
  const [adding, setAdding] = useState(false);
  const field = () => formRef.current?.querySelector("input");

  function submit(event: FormEvent) {
    event.preventDefault();
    if (busy.current) return;
    if (badLength(name)) {
      setProblem("invalid_name");
      field()?.focus();
      return;
    }
    busy.current = true;
    setAdding(true);
    void (async () => {
      try {
        const place = await add({ parent_id: parent.id, name: cleanName(name) });
        onAdded();
        setName("");
        setProblem(null);
        say(t("places.added", { name: place.name }));
      } catch (error) {
        const reason = refusalOf(error);
        setProblem(refused.includes(reason) ? (reason as NameProblem) : "failed");
      } finally {
        busy.current = false;
        setAdding(false);
      }
      field()?.focus(); // ready for the next one, or to correct this one
    })();
  }

  return (
    <form ref={formRef} className={styles.add} onSubmit={submit} noValidate>
      <div>
        <TextInput
          label={label}
          pixelLabel
          placeholder={placeholder}
          value={name}
          autoComplete="off"
          readOnly={adding}
          aria-disabled={adding || undefined}
          aria-invalid={problem ? true : undefined}
          aria-describedby={problem ? noteId : undefined}
          onChange={(event) => {
            if (busy.current) return;
            setName(event.target.value);
            setProblem(null);
          }}
          action={
            <Button type="submit" variant="secondary" aria-disabled={adding || undefined}>
              {t("places.addKey")}
            </Button>
          }
        />
        <PlaceNote id={noteId} problem={problem} parent={parent.name} />
      </div>
    </form>
  );
}
