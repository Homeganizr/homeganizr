import { useEffect, useRef, useState, type ChangeEvent } from "react";
import { useTranslation } from "react-i18next";
import { Button } from "../../components/Button/Button";
import { Dialog } from "../../components/Dialog/Dialog";
import { pictureProblem, pictureTypes } from "../../pictures/queries";
import { sendNote } from "../../pictures/notes";
import styles from "./Picture.module.css";

/** A phone or tablet: it has a camera worth a key of its own. A computer ignores `capture`. */
const hasTouch = () => typeof window.matchMedia === "function" && window.matchMedia("(pointer: coarse)").matches;

type Props = {
  /** What is pictured, for the words. */
  name: string;
  /** The picture to show, if there is one. */
  shown?: { src: string; width?: number; height?: number };
  send: (file: File) => Promise<unknown>;
  remove: () => Promise<unknown>;
  /** A picture that is only chosen, not stored yet, is taken back without asking: nothing is erased. */
  confirmRemove?: boolean;
  /** Said in place of "Picture saved", when choosing does not save yet. */
  chosenText?: string;
  say: (text: string) => void;
  /** A note to start with: why the picture chosen before this screen was not saved. */
  firstNote?: string;
};

/** One picture: shown, added from the camera or a file, replaced or removed. */
export function PictureField({ name, shown, send, remove, confirmRemove = true, chosenText, say, firstNote }: Props) {
  const { t } = useTranslation();
  const camera = useRef<HTMLInputElement>(null);
  const files = useRef<HTMLInputElement>(null);
  const root = useRef<HTMLDivElement>(null);
  // One press, one request: set at once, whatever the render says.
  const busy = useRef(false);
  const [pending, setPending] = useState<"send" | "remove" | null>(null);
  const [note, setNote] = useState<string | null>(firstNote ?? null);
  const [confirming, setConfirming] = useState(false);
  const [removeFailed, setRemoveFailed] = useState(false);
  /** The address of a picture that did not load: it is shown as no picture, never as a broken image. */
  const [broken, setBroken] = useState<string | null>(null);
  const picture = shown && shown.src !== broken ? shown : undefined;
  const touch = hasTouch();

  // The key that was used may be gone (the empty view became the picture, or back): the keyboard goes to one that stays.
  const [settled, setSettled] = useState(0);
  useEffect(() => {
    if (settled && document.activeElement === document.body) root.current?.querySelector("button")?.focus();
  }, [settled]);

  function open(input: HTMLInputElement | null) {
    if (!busy.current) input?.click();
  }

  function chosen(event: ChangeEvent<HTMLInputElement>) {
    const file = event.target.files?.[0];
    // Cleared so that choosing the same file again is a change.
    event.target.value = "";
    if (!file || busy.current) return;
    const wrong = pictureProblem(file);
    if (wrong) return setNote(wrong === "type" ? t("picture.wrongType") : t("picture.tooLarge"));
    busy.current = true;
    setPending("send");
    setNote(null);
    void (async () => {
      try {
        await send(file);
        setBroken(null);
        say(chosenText ?? t("picture.saved"));
      } catch (error) {
        setNote(sendNote(t, error));
      }
      busy.current = false;
      setPending(null);
      setSettled((count) => count + 1);
    })();
  }

  function closeConfirm() {
    if (busy.current) return;
    setConfirming(false);
    setRemoveFailed(false);
  }

  function takeAway() {
    if (busy.current) return;
    busy.current = true;
    setPending("remove");
    setNote(null);
    setRemoveFailed(false);
    void (async () => {
      try {
        await remove();
        setConfirming(false);
        say(t("picture.removed"));
      } catch {
        setRemoveFailed(true);
      }
      busy.current = false;
      setPending(null);
      setSettled((count) => count + 1);
    })();
  }

  const off = pending !== null || undefined;
  const keys = (
    <>
      {touch ? (
        <Button size="sm" aria-disabled={off} onClick={() => open(camera.current)}>
          {t("picture.takePhoto")}
        </Button>
      ) : null}
      <Button
        size="sm"
        aria-disabled={off}
        aria-label={picture && !touch ? t("picture.replaceName") : undefined}
        onClick={() => open(files.current)}
      >
        {touch ? t("picture.chooseFile") : picture ? t("picture.replace") : t("picture.add")}
      </Button>
    </>
  );

  return (
    <div ref={root} className={picture ? styles.pic : `${styles.pic} ${styles.none}`}>
      {picture ? (
        <div className={styles.frame}>
          <img
            src={picture.src}
            width={picture.width}
            height={picture.height}
            alt={t("picture.of", { name })}
            onError={() => setBroken(picture.src)}
          />
        </div>
      ) : null}
      <div className={styles.keys}>
        {keys}
        {picture ? (
          <Button
            variant="discard"
            size="sm"
            aria-disabled={off}
            aria-label={t("picture.removeName")}
            onClick={() => {
              if (busy.current) return;
              if (confirmRemove) setConfirming(true);
              else takeAway();
            }}
          >
            {t("picture.remove")}
          </Button>
        ) : null}
      </div>
      {picture ? null : <span className={styles.hint}>{t("picture.hint")}</span>}
      <input
        ref={camera}
        type="file"
        accept={pictureTypes}
        capture="environment"
        data-picture="camera"
        hidden
        onChange={chosen}
      />
      <input ref={files} type="file" accept={pictureTypes} data-picture="file" hidden onChange={chosen} />
      <div role="status" aria-live="polite">
        {pending === "send" ? <p className={styles.hint}>{t("picture.sending")}</p> : null}
        {note ? <p className={styles.note}>{note}</p> : null}
      </div>
      <Dialog
        open={confirming}
        onClose={closeConfirm}
        barLabel={t("picture.removeBar")}
        title={t("picture.removeTitle")}
        actions={
          <>
            <Button data-autofocus onClick={closeConfirm} aria-disabled={off}>
              {t("places.keepKey")}
            </Button>
            <Button variant="discard" onClick={takeAway} aria-disabled={off}>
              {t("picture.removeBar")}
            </Button>
          </>
        }
      >
        <p>{t("picture.removeText", { name })}</p>
        <div role="status" aria-live="polite">
          {removeFailed ? <p className={styles.note}>{t("picture.removeFailed")}</p> : null}
        </div>
      </Dialog>
    </div>
  );
}
