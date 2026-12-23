import { useEffect, useRef, useState, type FormEvent } from "react";
import { useTranslation } from "react-i18next";
import { useLocation, useNavigate, useParams, useSearchParams } from "react-router";
import { useQuery, useQueryClient } from "@tanstack/react-query";
import { ServerMessage } from "../../api/serverMessage";
import { Button, ButtonLink } from "../../components/Button/Button";
import { Dialog } from "../../components/Dialog/Dialog";
import { EmptyState } from "../../components/EmptyState/EmptyState";
import { TextInput } from "../../components/TextInput/TextInput";
import { Heading, Label } from "../../components/Type/Type";
import { useCounting } from "../../items/counting";
import { keepClearOfKeys, pinnedKeys } from "../../lib/pinnedKeys";
import { sendNote } from "../../pictures/notes";
import { useItemPicture } from "../../pictures/queries";
import { unsentReporter } from "../../pictures/unsent";
import { startUpload } from "../../pictures/uploads";
import { sessionEpoch } from "../../session/queries";
import {
  itemKeys,
  itemQuery,
  useAddItem,
  useDeleteItem,
  useMoveItem,
  useUpdateItem,
  type Item,
} from "../../items/queries";
import { useSingleShot } from "../../lib/useSingleShot";
import { usePlaces, type Place } from "../../places/queries";
import { chainOf, homeOf } from "../../places/tree";
import type { components } from "../../api/gen/schema";
import { Panel } from "../House/Panel";
import { useAnnouncer } from "../House/useAnnouncer";
import { ItemPicture } from "./ItemPicture";
import { PlacePicker } from "./PlacePicker";
import styles from "./Item.module.css";

const nameLimit = 120;
const numbers = "numeric" as const;
const isGone = (error: unknown) => error instanceof ServerMessage && error.status === 404;

/** Adding an item (/things/items/new), or editing, moving and deleting one. */
export function ItemScreen() {
  const { itemId = "" } = useParams();
  return <ItemPage key={itemId} itemId={itemId === "new" ? null : itemId} />;
}

function ItemPage({ itemId }: { itemId: string | null }) {
  const { t } = useTranslation();
  const places = usePlaces();
  const item = useQuery({ ...itemQuery(itemId ?? ""), enabled: itemId !== null });
  const counting = useCounting();
  const once = useSingleShot();
  // This member's own delete, on its way: a read answering "not found" does not take the screen away.
  const [deleting, setDeleting] = useState(false);
  // A save or move was answered "not found": said at once, without waiting for the item to be read again.
  const [gone, setGone] = useState(false);

  if (itemId !== null && !deleting && (gone || isGone(item.error))) return <Gone />;
  if (!places.data || (itemId !== null && !item.data)) {
    if (places.isFetching || item.isFetching) return <p className={styles.dim}>{t("item.loading")}</p>;
    return (
      <EmptyState
        title={t("item.loadFailed")}
        action={
          <Button
            size="sm"
            onClick={() =>
              void once(async () => void (await Promise.all([places.refetch(), itemId ? item.refetch() : null])))
            }
          >
            {t("items.retry")}
          </Button>
        }
      />
    );
  }
  // A count still on its way shows in the field as it does on the row.
  const stored = item.data ? { ...item.data, quantity: counting.shown(item.data, item.data) } : null;
  return <Form stored={stored} places={places.data} setDeleting={setDeleting} onGone={() => setGone(true)} />;
}

function Gone() {
  const { t } = useTranslation();
  const root = useRef<HTMLDivElement>(null);
  useEffect(() => {
    if (document.activeElement === document.body) root.current?.querySelector("a")?.focus();
  }, []);
  return (
    <div ref={root}>
      <Heading look="h1">{t("item.gone")}</Heading>
      <div className={styles.goneKeys}>
        <ButtonLink to="/things" variant="primary" size="sm">
          {t("item.goneAction")}
        </ButtonLink>
      </div>
    </div>
  );
}

type Field = "name" | "notes" | "quantity" | "minimum" | "expires_on";
type Problem = { field?: Field; text: string };

type FormProps = {
  stored: Item | null;
  places: Place[];
  setDeleting: (deleting: boolean) => void;
  onGone: () => void;
};

function Form({ stored, places, setDeleting, onGone }: FormProps) {
  const { t } = useTranslation();
  const navigate = useNavigate();
  const queryClient = useQueryClient();
  const [params] = useSearchParams();
  const { say, region } = useAnnouncer();
  const add = useAddItem();
  const update = useUpdateItem();
  const move = useMoveItem();
  const remove = useDeleteItem();
  const picture = useItemPicture();
  // A new item's picture, held until the item has an id.
  const [photo, setPhoto] = useState<File | null>(null);
  const location = useLocation();
  // Read once, then taken out of the history entry: Back or a reload must not say it again when it is no longer so.
  const carried = (location.state as { pictureNote?: string } | null)?.pictureNote;
  const [unsent] = useState(carried);
  useEffect(() => {
    if (carried) void navigate(".", { replace: true, state: null });
  }, [carried, navigate]);
  const home = homeOf(places)!;

  // What the member typed. A field not typed in follows the server, so a live change shows there.
  const [draft, setDraft] = useState<Partial<Record<Field, string>>>({});
  const server: Record<Field, string> = {
    name: stored?.name ?? "",
    notes: stored?.notes ?? "",
    quantity: stored?.quantity?.toString() ?? "",
    minimum: stored?.minimum?.toString() ?? "",
    expires_on: stored?.expires_on ?? "",
  };
  const value = (field: Field) => draft[field] ?? server[field];
  const [chosen, setChosen] = useState(() => params.get("place") ?? home.id);
  const placeId = stored ? stored.place_id : chosen;
  const chain = chainOf(places, placeId);
  const placeName = chain.at(-1)?.name ?? "";
  const back = `/things/${chain.length ? placeId : home.id}`;

  const busy = useRef(false);
  const counting = useCounting();
  // A save or delete answered after the member left does not pull them back.
  const here = useRef(true);
  useEffect(() => {
    here.current = true;
    return () => {
      here.current = false;
    };
  }, []);
  const [pending, setPending] = useState(false);
  const [problem, setProblem] = useState<Problem | null>(null);
  // A new item's picture on its way.
  const [sending, setSending] = useState(false);
  const [picking, setPicking] = useState(false);
  const [moveProblem, setMoveProblem] = useState<string | null>(null);
  const [confirming, setConfirming] = useState(false);
  const [deleteProblem, setDeleteProblem] = useState(false);
  const form = useRef<HTMLFormElement>(null);
  // A note that belongs to no field may be far below the keys pinned on the phone: it is brought into view.
  const note = useRef<HTMLParagraphElement>(null);
  useEffect(() => {
    if (sending || (problem && !problem.field)) note.current?.scrollIntoView?.({ block: "center" });
  }, [problem, sending]);

  function start() {
    busy.current = true;
    setPending(true);
  }
  function stop() {
    busy.current = false;
    setPending(false);
  }

  function field(name: Field) {
    return {
      name,
      value: value(name),
      readOnly: pending,
      "aria-invalid": problem?.field === name || undefined,
      "aria-describedby": problem?.field === name ? "item-problem" : undefined,
      onChange: (event: { target: { value: string } }) => {
        if (busy.current) return;
        const typed = event.target.value;
        setDraft((before) => ({ ...before, [name]: typed === server[name] ? undefined : typed }));
        setProblem(null);
      },
    };
  }

  function refuse(found: Problem) {
    setProblem(found);
    if (found.field) form.current?.querySelector<HTMLElement>(`[name="${found.field}"]`)?.focus();
  }

  function check(): Problem | null {
    const name = value("name").trim();
    if (!name || [...name.normalize("NFC")].length > nameLimit) return { field: "name", text: t("item.noteName") };
    for (const which of ["quantity", "minimum"] as const) {
      const typed = value(which).trim();
      if (typed && !(/^\d+$/.test(typed) && Number(typed) <= 9999)) return { field: which, text: t("item.noteNumber") };
    }
    // A date field with a part missing reads as empty, which would remove the date.
    if (form.current?.querySelector<HTMLInputElement>('[name="expires_on"]')?.validity.badInput)
      return { field: "expires_on", text: t("item.noteDate") };
    return null;
  }

  /** The fields that differ from the server's: only those are sent. */
  function changes(): components["schemas"]["UpdateItemRequest"] {
    const body: components["schemas"]["UpdateItemRequest"] = {};
    const touched = (name: Field) => draft[name] !== undefined && draft[name] !== server[name];
    if (touched("name")) body.name = value("name").trim();
    if (touched("notes")) body.notes = value("notes");
    if (touched("quantity")) {
      if (value("quantity").trim() === "") body.no_quantity = true;
      else body.quantity = Number(value("quantity"));
    }
    if (touched("minimum")) {
      if (value("minimum").trim() === "") body.no_minimum = true;
      else body.minimum = Number(value("minimum"));
    }
    if (touched("expires_on")) {
      if (value("expires_on") === "") body.no_expiry = true;
      else body.expires_on = value("expires_on");
    }
    return body;
  }

  function noteFor(error: unknown): Problem {
    const code = error instanceof ServerMessage ? error.code : undefined;
    if (code === "place_not_found") return { text: t("picker.parentGone") };
    // The server's words say which rule, in the member's language.
    const fields: Record<string, Field | undefined> = {
      invalid_name: "name",
      invalid_notes: "notes",
      invalid_expiry: "expires_on",
      too_many_items: undefined,
    };
    if (code !== undefined && code in fields) return { field: fields[code], text: (error as ServerMessage).message };
    return { text: t("item.noteFailed") };
  }

  function submit(event: FormEvent) {
    event.preventDefault();
    if (busy.current) return;
    const wrong = check();
    if (wrong) return refuse(wrong);
    if (!stored && chain.length === 0) return refuse({ text: t("picker.parentGone") });
    const body = stored ? changes() : null;
    if (stored && Object.keys(body!).length === 0) return void navigate(`${back}?mark=${stored.id}`, { replace: true });
    start();
    setProblem(null);
    // A new item's picture is on its way from this press: signing out waits for the item and then the picture.
    const upload = !stored && photo ? startUpload(queryClient) : null;
    const pressedIn = sessionEpoch(queryClient);
    const report = unsentReporter(queryClient);
    void (async () => {
      try {
        // Presses still on their way go first: a typed quantity is not to be counted on top of.
        const counted = stored && counting.settle(stored.id);
        if (counted) await counted;
        const saved = stored
          ? await update({ itemId: stored.id, body: body! })
          : await add({
              place_id: chosen,
              name: value("name").trim(),
              ...(value("notes").trim() ? { notes: value("notes") } : {}),
              ...(value("quantity").trim() ? { quantity: Number(value("quantity")) } : {}),
              ...(value("minimum").trim() ? { minimum: Number(value("minimum")) } : {}),
              ...(value("expires_on") ? { expires_on: value("expires_on") } : {}),
            });
        if (upload && photo) {
          setSending(true);
          try {
            await picture.set({ itemId: saved.id, file: photo, upload });
          } catch (error) {
            // The session ended: the sign-in screen says what has to be said.
            if (sessionEpoch(queryClient) !== pressedIn) return;
            // The item is saved: its own page says why the picture is not, so that saving again adds no second item.
            if (!here.current) report({ what: "send", name: saved.name, error });
            else
              void navigate(`/things/items/${saved.id}`, {
                replace: true,
                state: { pictureNote: sendNote(t, error) },
              });
            return;
          }
        }
        if (here.current) void navigate(`/things/${saved.place_id}?mark=${saved.id}`, { replace: true });
      } catch (error) {
        upload?.end(false);
        stop();
        if (isGone(error)) onGone();
        else refuse(noteFor(error));
      }
    })();
  }

  function closePicker() {
    if (busy.current) return;
    setPicking(false);
    setMoveProblem(null);
  }

  function choose(to: Place) {
    if (busy.current) return;
    if (!stored) {
      setChosen(to.id);
      setProblem(null);
      return closePicker();
    }
    if (to.id === stored.place_id) return closePicker();
    start();
    setMoveProblem(null);
    void (async () => {
      try {
        const moved = await move({ itemId: stored.id, placeId: to.id });
        // The answer is the whole item: it shows at once, until the read that follows.
        queryClient.setQueryData(itemKeys.one(stored.id), moved);
        say(t("item.moved", { name: moved.name, place: to.name }));
      } catch (error) {
        if (isGone(error)) return onGone();
        stop();
        return setMoveProblem(noteFor(error).text);
      }
      stop();
      setPicking(false);
    })();
  }

  function closeDelete() {
    if (busy.current) return;
    setConfirming(false);
    setDeleteProblem(false);
  }

  function confirmDelete() {
    if (busy.current || !stored) return;
    start();
    setDeleting(true);
    setDeleteProblem(false);
    void (async () => {
      try {
        await remove(stored.id);
      } catch (error) {
        if (!isGone(error)) {
          stop();
          setDeleting(false);
          return setDeleteProblem(true);
        }
      }
      if (here.current) void navigate(back, { replace: true });
    })();
  }

  const fields = {
    name: field("name"),
    notes: field("notes"),
    quantity: field("quantity"),
    minimum: field("minimum"),
    expiry: field("expires_on"),
  };
  const title = stored ? t("item.editTitle") : t("item.newTitle");

  return (
    <>
      <div className={styles.back}>
        <ButtonLink to={back} size="sm">
          <span aria-hidden="true">◄</span> {t("item.back")}
        </ButtonLink>
      </div>
      <Label as="p" tint="yellow" className={styles.eyebrow}>
        {t("item.eyebrow")}
      </Label>
      <Heading look="h1">{title}</Heading>
      <form ref={form} className={styles.form} onSubmit={submit} {...keepClearOfKeys} noValidate>
        <Panel id="item-what" title={t("item.whatPanel")}>
          <div className={styles.fields}>
            <TextInput label={t("item.name")} look="title" autoComplete="off" maxLength={600} {...fields.name} />
            <div>
              <p className={styles.fieldLabel}>{t("item.where")}</p>
              <div className={styles.where}>
                <span className={styles.path}>
                  {chain.length ? chain.map((place) => <span key={place.id}>{place.name}</span>) : t("item.noPlace")}
                </span>
                <Button
                  variant="secondary"
                  size="sm"
                  aria-label={stored ? t("item.moveName") : t("item.changePlace")}
                  onClick={() => {
                    if (!busy.current) setPicking(true);
                  }}
                >
                  {stored ? t("item.moveKey") : t("item.changePlace")}
                </Button>
              </div>
            </div>
            <TextInput
              multiline
              label={t("item.notes")}
              placeholder={t("item.notesPlaceholder")}
              maxLength={4000}
              {...fields.notes}
            />
          </div>
        </Panel>
        <Panel id="item-count" title={t("item.countPanel")}>
          <div className={styles.fields}>
            <div className={styles.numbers}>
              <TextInput label={t("item.quantity")} look="num" inputMode={numbers} {...fields.quantity} />
              <TextInput label={t("item.minimum")} look="num" inputMode={numbers} {...fields.minimum} />
            </div>
            <p className={styles.hint}>{t("item.optional")}</p>
            <TextInput type="date" look="date" label={t("item.expiry")} {...fields.expiry} />
          </div>
        </Panel>
        <Panel id="item-picture" title={t("picture.title")}>
          <div className={styles.fields}>
            <ItemPicture
              stored={stored}
              name={value("name")}
              chosen={photo}
              onChoose={setPhoto}
              say={say}
              firstNote={unsent}
              locked={!stored && pending}
              isLocked={() => !stored && busy.current}
            />
          </div>
        </Panel>
        <div className={problem || sending ? undefined : "sr-only"} role="status" aria-live="polite">
          {sending ? (
            <p ref={note} className={styles.hint}>
              {t("picture.sending")}
            </p>
          ) : null}
          {problem ? (
            <p ref={note} id="item-problem" className={styles.note}>
              {problem.text}
            </p>
          ) : null}
        </div>
        <div ref={pinnedKeys} className={styles.actions}>
          <Button type="submit" variant="primary" aria-disabled={pending || undefined}>
            {t("item.saveKey")}
          </Button>
          <ButtonLink to={back}>{t("places.cancelKey")}</ButtonLink>
        </div>
        {stored ? (
          <Panel id="item-delete" title={t("item.deletePanel")}>
            <div className={styles.lifecycle}>
              <span className={styles.dim}>{t("item.deleteHint")}</span>
              <Button
                variant="discard"
                onClick={() => {
                  if (!busy.current) setConfirming(true);
                }}
              >
                {t("item.deleteKey")}
              </Button>
            </div>
          </Panel>
        ) : null}
      </form>

      <Dialog
        sheet
        open={picking}
        onClose={closePicker}
        barLabel={stored ? t("picker.moveTitle", { name: stored.name }) : t("item.chooseTitle")}
        title={stored ? t("picker.moveTitle", { name: stored.name }) : t("item.chooseTitle")}
      >
        <PlacePicker
          places={places}
          start={chain.length ? placeId : home.id}
          confirmLabel={() => (stored ? t("picker.moveHere") : t("item.chooseKey"))}
          busy={pending}
          problem={moveProblem}
          onBrowse={() => setMoveProblem(null)}
          onCancel={closePicker}
          onConfirm={choose}
        />
      </Dialog>

      <Dialog
        open={confirming}
        onClose={closeDelete}
        barLabel={t("item.deleteKey")}
        title={t("item.deleteTitle", { name: stored?.name ?? "" })}
        actions={
          <>
            <Button data-autofocus onClick={closeDelete} aria-disabled={pending || undefined}>
              {t("places.keepKey")}
            </Button>
            <Button variant="discard" onClick={confirmDelete} aria-disabled={pending || undefined}>
              {t("item.deleteKey")}
            </Button>
          </>
        }
      >
        <p>{t("item.deleteText", { place: placeName })}</p>
        <div role="status" aria-live="polite">
          {deleteProblem ? <p className={styles.note}>{t("item.noteFailed")}</p> : null}
        </div>
      </Dialog>
      {region}
    </>
  );
}
