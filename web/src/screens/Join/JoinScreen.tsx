import { useEffect, useRef, useState, type Dispatch, type FormEvent, type SetStateAction } from "react";
import { useTranslation } from "react-i18next";
import { useLocation, useNavigate } from "react-router";
import { ServerMessage } from "../../api/serverMessage";
import { Button, ButtonLink } from "../../components/Button/Button";
import { TextInput } from "../../components/TextInput/TextInput";
import { AuthHeading, AuthLayout, authStyles } from "../Auth/AuthLayout";
import { NoteRegion, useNote } from "../Auth/Note";
import { maxPasswordLength } from "../Auth/password";
import { RedirectIfMember, SessionStatus } from "../../session/RequireMember";
import { useAcceptInvite, useCookieRequest, useMe } from "../../session/queries";

/** The password must have at least this many characters (counted as characters, as the server does). */
const minPasswordLength = 10;

function readToken(hash: string) {
  const [token, duplicate] = new URLSearchParams(hash.slice(1)).getAll("token");
  return token && duplicate === undefined && [...token].length <= 256 ? token : null;
}

export type JoinLinks = Map<string, string>;
type JoinHistoryState = { joinEntry?: string };

/**
 * The page the invite email opens (`/join#token=...`). The token is read from the fragment, taken off the visible
 * address at once and kept in memory only, in an entry of its own that the browser history points to; it is sent only
 * in the body of the request the person starts by pressing Join.
 */
export function JoinScreen({ links, setLinks }: { links: JoinLinks; setLinks: Dispatch<SetStateAction<JoinLinks>> }) {
  const location = useLocation();
  const { hash, pathname, search, state } = location;
  const navigate = useNavigate();
  const scrubbed = useRef<typeof location | null>(null);

  useEffect(() => {
    if (!hash || scrubbed.current === location) return;
    scrubbed.current = location;
    // Native fragment navigation can reuse a router key: give each replacement its own id and keep the token in memory.
    const joinEntry = crypto.getRandomValues(new Uint32Array(4)).join("-");
    const token = readToken(hash);
    if (token) setLinks((current) => new Map(current).set(joinEntry, token));
    void navigate({ pathname, search }, { replace: true, state: { ...state, joinEntry } });
  }, [hash, location, navigate, pathname, search, setLinks, state]);

  // A session is sent on to Now only when this screen's own action made it (Join worked, or the person asked to open
  // the account they are signed in to). One found any other way, however late, is told (JoinSignedIn), not skipped.
  const [entering, setEntering] = useState(false);
  const me = useMe();

  // Clean the address before mounting the auth gate, which may itself redirect an already signed-in member.
  if (hash) return null;
  const entry = (state as JoinHistoryState | null)?.joinEntry;
  const token = entry === undefined ? undefined : links.get(entry);
  if (me.data === undefined) return <SessionStatus />;
  if (me.data && !entering && token) return <JoinSignedIn />;
  return (
    <RedirectIfMember>
      {entry !== undefined && token ? (
        <JoinForm
          key={entry}
          token={token}
          setEntering={setEntering}
          forgetLink={() =>
            setLinks((current) => {
              const remaining = new Map(current);
              remaining.delete(entry);
              return remaining;
            })
          }
        />
      ) : (
        <JoinUnusable />
      )}
    </RedirectIfMember>
  );
}

/**
 * The link opened in a browser that is already signed in: nobody is joined (the link stays usable, held in memory
 * for when the person signs out), and the person is told so and can open the account they are signed in to.
 */
function JoinSignedIn() {
  const { t } = useTranslation();
  return (
    <AuthLayout variant="compact" headingId="join-title">
      <AuthHeading id="join-title" title={t("screens.join.title")} />
      <p className={[authStyles.intro, authStyles.confirmationIntro].join(" ")}>{t("screens.join.alreadySignedIn")}</p>
      <div className={authStyles.start}>
        <ButtonLink to="/now" variant="primary" size="lg" block>
          {t("screens.join.openAccount")}
        </ButtonLink>
      </div>
    </AuthLayout>
  );
}

/** The one screen for every link that cannot be used, whatever the reason. */
function JoinUnusable() {
  const { t } = useTranslation();
  return (
    <AuthLayout variant="compact" headingId="join-unusable">
      <AuthHeading id="join-unusable" title={t("screens.join.unusableTitle")} />
      <p className={[authStyles.intro, authStyles.confirmationIntro].join(" ")}>{t("screens.join.unusableIntro")}</p>
      <div className={authStyles.start}>
        <ButtonLink to="/signin" variant="primary" size="lg" block>
          {t("screens.join.signIn")}
        </ButtonLink>
      </div>
    </AuthLayout>
  );
}

type Note = { field?: "password" } & (
  | { kind: "passwordShort" | "passwordLong" | "unavailable" | "conflict" }
  | { kind: "server"; message: string }
);

function JoinForm({ token, setEntering, forgetLink }: { token: string; setEntering: (entering: boolean) => void; forgetLink: () => void }) {
  const { t } = useTranslation();
  const passwordField = useRef<HTMLInputElement>(null);
  const [showPassword, setShowPassword] = useState(false);
  const { note, noteKey, noteId, show, clear, about } = useNote<Note>();
  const join = useAcceptInvite();
  const me = useMe();
  const once = useCookieRequest();
  const passwordId = "join-password";
  const passwordMark = about("password");
  const conflict = note?.kind === "conflict";

  function openAccount() {
    // RedirectIfMember opens the account once the session query knows who is signed in.
    setEntering(true);
    void once(async () => {
      const refreshed = await me.refetch();
      if (refreshed.isSuccess && refreshed.data === null) {
        setEntering(false);
        clear();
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
      setEntering(true);
      try {
        // null: the server cannot use the link. Either way the link is not needed any more: the person is in, or told.
        const joined = await join.submit({ token, password });
        if (joined === null) setEntering(false);
        if (joined !== undefined) forgetLink();
      } catch (error) {
        setEntering(false);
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
    <AuthLayout variant="compact" headingId="join-title">
      <AuthHeading id="join-title" title={t("screens.join.title")} />
      <form className={authStyles.form} method="post" onSubmit={submit}>
        <NoteRegion noteKey={noteKey} noteId={noteId}>
          {note ? (
            <>
              {note.kind === "passwordShort" ? t("screens.create.passwordShort") : null}
              {note.kind === "passwordLong" ? t("screens.create.passwordLong", { max: maxPasswordLength }) : null}
              {note.kind === "unavailable" ? t("screens.join.unavailable") : null}
              {note.kind === "server" ? note.message : null}
              {conflict ? t("screens.join.alreadySignedIn") : null}
              {conflict && me.isError ? <> {t("session.unavailable")}</> : null}
            </>
          ) : null}
        </NoteRegion>
        <TextInput
          ref={passwordField}
          id={passwordId}
          label={t("screens.signIn.password")}
          name="password"
          type={showPassword ? "text" : "password"}
          autoComplete="new-password"
          autoCapitalize="none"
          spellCheck={false}
          readOnly={join.isPending}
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
          <Button type="submit" variant="primary" size="lg" block aria-disabled={join.isPending || undefined}>
            {t("screens.join.submit")}
          </Button>
        </div>
        {conflict ? (
          <Button variant="quiet" onClick={openAccount} aria-disabled={me.isFetching || undefined}>
            {t("screens.join.openAccount")}
          </Button>
        ) : null}
      </form>
    </AuthLayout>
  );
}
