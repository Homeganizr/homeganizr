import { useEffect, useRef, useState, type ChangeEvent } from "react";
import { useTranslation } from "react-i18next";
import { useQueryClient } from "@tanstack/react-query";
import { ServerMessage } from "../../api/serverMessage";
import { Button } from "../../components/Button/Button";
import { Dialog } from "../../components/Dialog/Dialog";
import { reveal } from "../../lib/pinnedKeys";
import { pictureProblem, pictureTypes } from "../../pictures/queries";
import { sendNote } from "../../pictures/notes";
import { unsentReporter } from "../../pictures/unsent";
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
  /** The keys take nothing: what is held is being sent. `isLocked` answers before the next render does. */
  locked?: boolean;
  isLocked?: () => boolean;
};

/** One picture: shown, added from the camera or a file, replaced or removed. */
export function PictureField({
  name,
  shown,
  send,
  remove,
  confirmRemove = true,
  chosenText,
  say,
  firstNote,
  locked,
  isLocked,
}: Props) {
  const queryClient = useQueryClient();
  const { t } = useTranslation();
  const camera = useRef<HTMLInputElement>(null);
  const files = useRef<HTMLInputElement>(null);
  const root = useRef<HTMLDivElement>(null);
  // One press, one request: set at once, whatever the render says.
  const busy = useRef(false);
  const [pending, setPending] = useState<"send" | "remove" | null>(null);
  const [note, setNote] = useState<string | null>(firstNote ?? null);
  const [confirming, setConfirming] = useState(false);
  const [removeFailed, setRemoveFailed] = useState<string | null>(null);
  /** The address of a picture that did not load: a line stands in for it, never a broken image. */
  const [broken, setBroken] = useState<string | null>(null);
  const touch = hasTouch();
  const held = () => busy.current || !!isLocked?.();

  // Whether anyone is still here to be told how a change ended.
  const here = useRef(true);
  useEffect(() => {
    here.current = true;
    return () => {
      here.current = false;
    };
  }, []);

  // Arriving with a note: it is brought into view and takes the keyboard, so that it is seen and read.
  const noteLine = useRef<HTMLParagraphElement>(null);
  useEffect(() => {
    noteLine.current?.scrollIntoView?.({ block: "center" });
    noteLine.current?.focus({ preventScroll: true });
  }, []);

  // The key that was used may be gone (the empty view became the picture): the keyboard goes to one that stays. The
  // picture or a note may also have pushed it behind keys pinned over the page: it and the note are scrolled clear.
  const [settled, setSettled] = useState(0);
  useEffect(() => {
    if (!settled) return;
    if (document.activeElement === document.body) root.current?.querySelector("button")?.focus();
    const focused = document.activeElement;
    // Somebody who went on to another field while the picture was sent is left there.
    if (!focused || !root.current?.contains(focused)) return;
    reveal(focused);
    if (noteLine.current) reveal(noteLine.current);
  }, [settled]);

  // A removal is done, for the member, when the picture has left the screen: the lists may be read after the answer.
  const removing = useRef(false);
  const present = !!shown;
  const announce = useRef(say);
  useEffect(() => {
    announce.current = say;
  });
  useEffect(() => {
    if (!removing.current || present || confirming) return;
    removing.current = false;
    announce.current(t("picture.removed"));
    if (document.activeElement === document.body) root.current?.querySelector("button")?.focus();
  }, [present, confirming, t]);

  function open(input: HTMLInputElement | null) {
    if (!held()) input?.click();
  }

  function chosen(event: ChangeEvent<HTMLInputElement>) {
    const file = event.target.files?.[0];
    // Cleared so that choosing the same file again is a change.
    event.target.value = "";
    if (!file || held()) return;
    const wrong = pictureProblem(file);
    if (wrong) {
      setNote(wrong === "type" ? t("picture.wrongType") : t("picture.tooLarge"));
      return setSettled((count) => count + 1);
    }
    busy.current = true;
    setPending("send");
    setNote(null);
    const report = unsentReporter(queryClient);
    void (async () => {
      try {
        await send(file);
        setBroken(null);
        say(chosenText ?? t("picture.saved"));
      } catch (error) {
        if (!here.current) return report({ what: "send", name, error });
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
    setRemoveFailed(null);
  }

  function takeAway() {
    if (busy.current) return;
    busy.current = true;
    setPending("remove");
    setNote(null);
    setRemoveFailed(null);
    const report = unsentReporter(queryClient);
    void (async () => {
      // Set before the change: a held picture leaves the screen before `remove` has answered.
      removing.current = true;
      try {
        await remove();
        setConfirming(false);
      } catch (error) {
        removing.current = false;
        if (!here.current) return report({ what: "remove", name, error });
        // The server's words for these say how long to wait, or that it is not the picture's fault.
        const spoken =
          error instanceof ServerMessage && ["too_many_requests", "unavailable"].includes(error.code ?? "");
        setRemoveFailed(spoken ? error.message : t("picture.removeFailed"));
      }
      busy.current = false;
      setPending(null);
    })();
  }

  const off = pending !== null || locked || undefined;
  const picture = shown;
  const keys = (
    <>
      {touch ? (
        <Button
          size="sm"
          aria-disabled={off}
          aria-label={picture ? t("picture.takePhotoReplace") : undefined}
          onClick={() => open(camera.current)}
        >
          {t("picture.takePhoto")}
        </Button>
      ) : null}
      <Button
        size="sm"
        aria-disabled={off}
        aria-label={picture ? (touch ? t("picture.chooseFileReplace") : t("picture.replaceName")) : undefined}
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
          {picture.src === broken ? (
            <p className={styles.broken}>{t("picture.loadFailed")}</p>
          ) : (
            <img
              src={picture.src}
              width={picture.width}
              height={picture.height}
              alt={t("picture.of", { name })}
              onError={() => setBroken(picture.src)}
            />
          )}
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
              if (held()) return;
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
        {note ? (
          <p ref={noteLine} tabIndex={-1} className={styles.note}>
            {note}
          </p>
        ) : null}
      </div>
      <Dialog
        open={confirming}
        onClose={closeConfirm}
        barLabel={t("picture.removeBar")}
        title={t("picture.removeTitle")}
        actions={
          <>
            <Button data-autofocus onClick={closeConfirm} aria-disabled={off}>
              {t("picture.keepKey")}
            </Button>
            <Button variant="discard" onClick={takeAway} aria-disabled={off}>
              {t("picture.removeBar")}
            </Button>
          </>
        }
      >
        <p>{t("picture.removeText", { name })}</p>
        <div role="status" aria-live="polite">
          {removeFailed ? <p className={styles.note}>{removeFailed}</p> : null}
        </div>
      </Dialog>
    </div>
  );
}
