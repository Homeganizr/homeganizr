import { useEffect, useRef, useState, type Dispatch, type FormEvent, type SetStateAction } from "react";
import { useTranslation } from "react-i18next";
import { useLocation, useNavigate } from "react-router";
import { ServerMessage } from "../../api/serverMessage";
import { Button, ButtonLink } from "../../components/Button/Button";
import { TextInput } from "../../components/TextInput/TextInput";
import { AuthHeading, AuthLayout, authStyles } from "../Auth/AuthLayout";
import { NoteRegion, useNote } from "../Auth/Note";
import { maxPasswordLength } from "../Auth/password";
import { readToken } from "../Join/JoinScreen";
import { RedirectIfMember, SessionStatus } from "../../session/RequireMember";
import { useCookieRequest, useMe, useResetPassword } from "../../session/queries";

/** The password must have at least this many characters (counted as characters, as the server does). */
const minPasswordLength = 10;

export type ResetLinks = Map<string, string>;
type Phase = "idle" | "working" | "entered";
type ResetHistoryState = { resetEntry?: string };

/**
 * The page the password-reset email opens (`/reset-password#token=...`). Same mechanics as the invite page: the token is
 * read from the fragment, taken off the visible address at once and kept in memory only, in an entry of its own that
 * the browser history points to; it is sent only in the body of the request the person starts by pressing the key.
 */
export function ResetPasswordScreen({ links, setLinks }: { links: ResetLinks; setLinks: Dispatch<SetStateAction<ResetLinks>> }) {
  const location = useLocation();
  const { hash, pathname, search, state } = location;
  const navigate = useNavigate();
  const scrubbed = useRef<typeof location | null>(null);

  useEffect(() => {
    if (!hash || scrubbed.current === location) return;
    scrubbed.current = location;
    // Native fragment navigation can reuse a router key: give each replacement its own id and keep the token in memory.
    const resetEntry = crypto.getRandomValues(new Uint32Array(4)).join("-");
    const token = readToken(hash);
    if (token) setLinks((current) => new Map(current).set(resetEntry, token));
    void navigate({ pathname, search }, { replace: true, state: { ...state, resetEntry } });
  }, [hash, location, navigate, pathname, search, setLinks, state]);

  // A session is sent on to Now only when this screen's own action confirmed it ("entered"). One found any other way,
  // however late and even while an action is "working", is told (the signed-in screen or the conflict note), not skipped.
  const [phase, setPhase] = useState<Phase>("idle");
  const me = useMe();

  // Clean the address before mounting anything that may redirect an already signed-in member.
  if (hash) return null;
  const entry = (state as ResetHistoryState | null)?.resetEntry;
  const token = entry === undefined ? undefined : links.get(entry);
  if (me.data === undefined) return <SessionStatus />;
  if (me.data && phase === "idle" && token) return <ResetSignedIn />;
  const form =
    entry !== undefined && token ? (
      <ResetForm
        key={entry}
        token={token}
        setPhase={setPhase}
        forgetLink={() =>
          setLinks((current) => {
            const remaining = new Map(current);
            remaining.delete(entry);
            return remaining;
          })
        }
      />
    ) : (
      <ResetUnusable signedIn={Boolean(me.data)} />
    );
  // Only "entered" lets the gate send the person to Now. A link that cannot be used stays on screen for a signed-in
  // browser too, with the way to its account.
  return phase === "entered" ? <RedirectIfMember>{form}</RedirectIfMember> : form;
}

/** The link opened in a browser that is already signed in: nothing is changed, and the link stays usable. */
function ResetSignedIn() {
  const { t } = useTranslation();
  return (
    <AuthLayout variant="compact" headingId="reset-title">
      <AuthHeading id="reset-title" title={t("screens.reset.title")} />
      <p className={[authStyles.intro, authStyles.confirmationIntro].join(" ")}>{t("screens.reset.alreadySignedIn")}</p>
      <div className={authStyles.start}>
        <ButtonLink to="/now" variant="primary" size="lg" block>
          {t("screens.reset.openAccount")}
        </ButtonLink>
      </div>
    </AuthLayout>
  );
}

/** The one screen for every link that cannot be used, whatever the reason (or no link at all). */
function ResetUnusable({ signedIn }: { signedIn: boolean }) {
  const { t } = useTranslation();
  return (
    <AuthLayout variant="compact" headingId="reset-unusable">
      <AuthHeading id="reset-unusable" title={t("screens.reset.unusableTitle")} />
      <div className={authStyles.start}>
        <ButtonLink to="/forgot-password" variant="primary" size="lg" block>
          {t("screens.reset.newLink")}
        </ButtonLink>
      </div>
      {signedIn ? (
        <div className={authStyles.start}>
          <ButtonLink to="/now" variant="secondary" size="lg" block>
            {t("screens.reset.openAccount")}
          </ButtonLink>
        </div>
      ) : null}
    </AuthLayout>
  );
}

type Note = { field?: "password" } & (
  | { kind: "passwordShort" | "passwordLong" | "unavailable" | "conflict" }
  | { kind: "server"; message: string }
);

function ResetForm({ token, setPhase, forgetLink }: { token: string; setPhase: (phase: Phase) => void; forgetLink: () => void }) {
  const { t } = useTranslation();
  const passwordField = useRef<HTMLInputElement>(null);
  const [showPassword, setShowPassword] = useState(false);
  const { note, noteKey, noteId, show, clear, about } = useNote<Note>();
  const reset = useResetPassword();
  const me = useMe();
  const once = useCookieRequest();
  const passwordId = "reset-password";
  const passwordMark = about("password");
  const conflict = note?.kind === "conflict";

  function openAccount() {
    setPhase("working");
    void once(async () => {
      const refreshed = await me.refetch();
      // Only this read's own success lets RedirectIfMember open the account.
      if (refreshed.isSuccess && refreshed.data) setPhase("entered");
      else {
        setPhase("idle");
        if (refreshed.isSuccess) clear();
      }
    });
  }

  function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const field = passwordField.current;
    if (!field?.value) return;
    const password = field.value;
    const length = [...password].length;
    if (length < minPasswordLength || length > maxPasswordLength) {
      show({ kind: length < minPasswordLength ? "passwordShort" : "passwordLong", field: "password" });
      field.focus();
      return;
    }
    void once(async () => {
      clear();
      setShowPassword(false);
      setPhase("working");
      try {
        // null: the server cannot use the link. Either way the link is not needed any more: the person is in, or told.
        const done = await reset.submit({ token, password });
        setPhase(done === null ? "idle" : "entered");
        if (done !== undefined) forgetLink();
      } catch (error) {
        setPhase("idle");
        field.value = "";
        if (error instanceof ServerMessage && error.status === 409) {
          show({ kind: "conflict" });
        } else if (error instanceof ServerMessage) {
          const short = error.code === "password_too_short";
          show({ kind: "server", message: error.message, field: short ? "password" : undefined }, { inLanguage: true });
          if (short) field.focus();
        } else {
          show({ kind: "unavailable" });
        }
      }
    });
  }

  return (
    <AuthLayout variant="compact" headingId="reset-title">
      <AuthHeading id="reset-title" title={t("screens.reset.title")} />
      <form className={authStyles.form} method="post" onSubmit={submit}>
        <NoteRegion noteKey={noteKey} noteId={noteId}>
          {note ? (
            <>
              {note.kind === "passwordShort" ? t("screens.create.passwordShort") : null}
              {note.kind === "passwordLong" ? t("screens.create.passwordLong", { max: maxPasswordLength }) : null}
              {note.kind === "unavailable" ? t("screens.reset.unavailable") : null}
              {note.kind === "server" ? note.message : null}
              {conflict ? t("screens.reset.alreadySignedIn") : null}
              {conflict && me.isError ? <> {t("session.unavailable")}</> : null}
            </>
          ) : null}
        </NoteRegion>
        <TextInput
          ref={passwordField}
          id={passwordId}
          label={t("screens.reset.password")}
          name="password"
          type={showPassword ? "text" : "password"}
          autoComplete="new-password"
          autoCapitalize="none"
          spellCheck={false}
          readOnly={reset.isPending}
          required
          hint={t("screens.create.passwordHint")}
          hintBefore
          {...passwordMark}
          action={
            <Button
              size="sm"
              aria-label={showPassword ? t("screens.signIn.hidePassword") : t("screens.signIn.showPassword")}
              aria-controls={passwordId}
              onClick={() => setShowPassword((shown) => !shown)}
            >
              {showPassword ? t("screens.signIn.hide") : t("screens.signIn.show")}
            </Button>
          }
        />
        <div className={authStyles.start}>
          <Button type="submit" variant="primary" size="lg" block aria-disabled={reset.isPending || undefined}>
            {t("screens.reset.submit")}
          </Button>
        </div>
        {conflict ? (
          <Button variant="quiet" onClick={openAccount} aria-disabled={me.isFetching || undefined}>
            {t("screens.reset.openAccount")}
          </Button>
        ) : null}
      </form>
    </AuthLayout>
  );
}
