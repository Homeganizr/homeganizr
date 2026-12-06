import { useMemo, useRef, useState, type FormEvent } from "react";
import { flushSync } from "react-dom";
import { Trans, useTranslation } from "react-i18next";
import { Link, Navigate } from "react-router";
import { useQueryClient } from "@tanstack/react-query";
import { ServerMessage } from "../../api/serverMessage";
import { useSingleShot } from "../../lib/useSingleShot";
import { Button } from "../../components/Button/Button";
import { Select } from "../../components/Select/Select";
import { TextInput } from "../../components/TextInput/TextInput";
import { Heading, Label } from "../../components/Type/Type";
import { languageNames, useLanguage } from "../../i18n";
import { LanguageControl } from "../../shell/LanguageControl";
import { SessionStatus } from "../../session/RequireMember";
import { householdCreationKey, useCreateHousehold, useHouseholdCreation } from "../../session/session";
import { AuthLayout, authStyles } from "../Auth/AuthLayout";
import { NoteRegion, useNote } from "../Auth/Note";
import styles from "./CreateHouseholdScreen.module.css";
import { browserTimeZone, reportedTimeZone, timeZoneChoices, zoneCity } from "./timeZones";

type CreateBody = Parameters<ReturnType<typeof useCreateHousehold>["mutateAsync"]>[0];

const zoneId = "create-zone";
const zonePickerId = "create-zone-picker";
const languageId = "create-language";

/** A password is at least this many characters (code points, so an emoji counts once). */
const minPasswordLength = 10;

/** A name is at most this many characters, counted as the server counts them: code points, so an emoji counts once. */
const maxNameLength = 80;

/** What the field holds, cut at `maxNameLength` characters. (`maxLength` counts UTF-16 units, so it would stop an emoji name at 40.) */
function clipName(value: string) {
  const characters = [...value];
  return characters.length > maxNameLength ? characters.slice(0, maxNameLength).join("") : value;
}

/**
 * Whether a name shows anything: it has a character that is not whitespace, zero-width or a format character (Unicode
 * Cf, which holds zero-width space and joiners, word joiner and the byte-order mark). A simple approximation of what
 * the server refuses as blank; the server stays the authority. The fillers (hangul filler, braille blank) count as visible here.
 */
function hasVisibleCharacter(name: string) {
  return /[^\s\p{Cf}]/u.test(name);
}

type Field = "name" | "email" | "password";
/** The fields a refusal can be about: the three inputs, and the time zone, whose picker opens. */
type About = Field | "timezone";
/**
 * What the note says, described and not yet worded: the screen words it when it draws it, in the language then in use.
 * `server` is a sentence the server wrote; `signIn` adds the link to the sign-in screen (the email already has an account).
 */
type Note = { field?: About } & (
  | { kind: "nameMissing" | "emailInvalid" | "passwordShort" | "unavailable" }
  | { kind: "server"; text: string; signIn?: boolean }
);

/** The field a refusal of the server is about, by its code. */
const fieldOfCode: Record<string, About> = {
  invalid_name: "name",
  invalid_email: "email",
  email_in_use: "email",
  password_too_short: "password",
  invalid_time_zone: "timezone",
};

/**
 * Create a household and its first member, who is signed in by the answer. Joining an existing household is by invite
 * only, so the screen says so before the form. Closed by the operator: the person is sent to sign-in.
 */
export function CreateHouseholdScreen() {
  const creation = useHouseholdCreation();
  if (creation.isPending) return <SessionStatus />;
  if (creation.data?.open === false) return <Navigate to="/signin" replace />;
  return <CreateForm />;
}

function NoteText({ note }: { note: Note }) {
  const { t } = useTranslation();
  switch (note.kind) {
    case "nameMissing":
      return t("screens.create.nameMissing");
    case "emailInvalid":
      return t("screens.create.emailInvalid");
    case "passwordShort":
      return t("screens.create.passwordShort");
    case "unavailable":
      return t("screens.create.unavailable");
    case "server":
      return (
        <>
          {note.text}
          {note.signIn ? (
            <>
              {" "}
              <Link className={authStyles.link} to="/signin">
                {t("screens.create.signInInstead")}
              </Link>
            </>
          ) : null}
        </>
      );
  }
}

function CreateForm() {
  const { t } = useTranslation();
  const queryClient = useQueryClient();
  const form = useRef<HTMLFormElement>(null);
  const zoneKey = useRef<HTMLButtonElement>(null);
  const languageKey = useRef<HTMLButtonElement>(null);
  const [showPassword, setShowPassword] = useState(false);
  const { note, noteKey, noteId, show, clear, about } = useNote<Note>();
  const [zone, setZone] = useState(browserTimeZone);
  const [zoneOpen, setZoneOpen] = useState(false);
  const [languageOpen, setLanguageOpen] = useState(false);
  const language = useLanguage();
  const zones = useMemo(() => timeZoneChoices(zone), [zone]);
  const create = useCreateHousehold();
  const once = useSingleShot();

  // What each field carries when a note is about it (its reason is read with it). Made here: attributes are text to the linter.
  const marks = { name: about("name"), email: about("email"), password: about("password"), timezone: about("timezone") };

  function focusField(name: Field) {
    (form.current?.elements.namedItem(name) as HTMLInputElement | null)?.focus();
  }

  // Opening a picker moves focus into it, as the mockup does; closing it puts focus back on its key.
  function openZone() {
    flushSync(() => setZoneOpen(true));
    document.getElementById(zoneId)?.focus();
  }
  function toggleZone() {
    if (zoneOpen) {
      setZoneOpen(false);
      zoneKey.current?.focus();
    } else {
      openZone();
    }
  }
  function toggleLanguage() {
    if (languageOpen) {
      setLanguageOpen(false);
      languageKey.current?.focus();
    } else {
      flushSync(() => setLanguageOpen(true));
      document.getElementById(languageId)?.querySelector<HTMLInputElement>("input:checked")?.focus();
    }
  }

  function ask(kind: "nameMissing" | "emailInvalid" | "passwordShort", field: Field) {
    show({ kind, field });
    focusField(field);
  }

  function refused(error: unknown) {
    // A refusal made on purpose comes in the person's language and is shown as it is; anything else is reported
    // (by the query client) and shown as a plain line.
    if (!(error instanceof ServerMessage) || error.status >= 500) {
      show({ kind: "unavailable" });
      return;
    }
    const field = error.code ? fieldOfCode[error.code] : undefined;
    show({ kind: "server", text: error.message, signIn: error.code === "email_in_use", field }, { inLanguage: true });
    if (field === "timezone") openZone();
    else if (field) focusField(field);
    // Closed since the screen was drawn: the form can no longer work, so ask again and let the screen leave for sign-in.
    if (error.code === "household_creation_closed") void queryClient.invalidateQueries({ queryKey: householdCreationKey });
  }

  function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const data = new FormData(event.currentTarget);
    const name = String(data.get("name") ?? "").trim();
    const email = String(data.get("email") ?? "").trim();
    const password = String(data.get("password") ?? "");
    if (!hasVisibleCharacter(name)) return ask("nameMissing", "name");
    if (!/^[^\s@]+@[^\s@]+$/.test(email)) return ask("emailInvalid", "email");
    if ([...password].length < minPasswordLength) return ask("passwordShort", "password");
    clear();
    const reported = reportedTimeZone();
    const fallBack = zone === browserTimeZone() && reported !== zone;
    void once(() => send({ name, email, password, time_zone: zone }, fallBack ? { name, email, password, time_zone: reported } : undefined));
  }

  /** Sends the request, and the second try with the browser's own zone name if the server did not know the first. */
  async function send(body: CreateBody, again?: CreateBody) {
    try {
      await create.mutateAsync(body);
    } catch (error) {
      if (again && error instanceof ServerMessage && error.code === "invalid_time_zone") {
        try {
          await create.mutateAsync(again);
        } catch (second) {
          refused(second);
        }
      } else {
        refused(error);
      }
    }
  }

  return (
    <AuthLayout variant="compact">
      <Label as="p" tint="yellow" className={authStyles.kicker}>
        {t("screens.create.kicker")}
      </Label>
      <Heading look="h1" className={authStyles.welcome}>
        {t("screens.create.title")}
      </Heading>
      <p className={authStyles.intro}>{t("screens.create.intro")}</p>

      <aside className={authStyles.aside} aria-labelledby="create-join-title">
        <p className={authStyles.asideTitle} id="create-join-title">
          {t("screens.create.joinTitle")}
        </p>
        <p>{t("screens.create.joinText")}</p>
      </aside>

      <form ref={form} className={authStyles.form} onSubmit={submit} noValidate>
        <NoteRegion noteKey={noteKey} noteId={noteId}>
          {note ? <NoteText note={note} /> : null}
        </NoteRegion>
        <TextInput
          label={t("screens.create.name")}
          name="name"
          autoComplete="name"
          placeholder={t("screens.create.namePlaceholder")}
          onChange={(event) => {
            const clipped = clipName(event.currentTarget.value);
            if (clipped !== event.currentTarget.value) event.currentTarget.value = clipped;
          }}
          {...marks.name}
        />
        <TextInput
          label={t("screens.signIn.email")}
          type="email"
          name="email"
          autoComplete="username"
          placeholder={t("screens.signIn.emailPlaceholder")}
          autoCapitalize="none"
          spellCheck={false}
          maxLength={254}
          {...marks.email}
        />
        <TextInput
          label={t("screens.signIn.password")}
          type={showPassword ? "text" : "password"}
          name="password"
          autoComplete="new-password"
          hint={t("screens.create.passwordHint")}
          maxLength={256}
          {...marks.password}
          action={
            <Button
              size="sm"
              aria-label={showPassword ? t("screens.signIn.hidePassword") : t("screens.signIn.showPassword")}
              onClick={() => setShowPassword((shown) => !shown)}
            >
              {showPassword ? t("screens.signIn.hide") : t("screens.signIn.show")}
            </Button>
          }
        />

        <div className={styles.tz}>
          <p className={styles.tzLine}>
            <Trans i18nKey="screens.create.zoneLine" values={{ zone: zoneCity(zone) }} components={{ b: <b /> }} />
          </p>
          <Button
            ref={zoneKey}
            size="sm"
            aria-label={zoneOpen ? t("screens.create.zoneDoneName") : t("screens.create.zoneChangeName")}
            aria-expanded={zoneOpen} aria-controls={zonePickerId} onClick={toggleZone}>
            {zoneOpen ? t("screens.create.zoneDone") : t("screens.create.zoneChange")}
          </Button>
        </div>
        {zoneOpen ? (
          <div id={zonePickerId} className={styles.picker}>
            <label className={styles.pickerLabel} htmlFor={zoneId}>
              {t("screens.create.zoneLabel")}
            </label>
            <Select id={zoneId} block value={zone} onChange={(event) => setZone(event.target.value)} {...marks.timezone}>
              {zones.map((name) => (
                <option key={name} value={name}>
                  {name}
                </option>
              ))}
            </Select>
          </div>
        ) : null}

        <div className={styles.tz}>
          <p className={styles.tzLine}>
            <Trans i18nKey="screens.create.languageLine" values={{ language: languageNames[language] }} components={{ b: <b lang={language} /> }} />
          </p>
          <Button
            ref={languageKey}
            size="sm"
            aria-label={languageOpen ? t("screens.create.languageDoneName") : t("screens.create.languageChangeName")}
            aria-expanded={languageOpen} aria-controls={languageId} onClick={toggleLanguage}>
            {languageOpen ? t("screens.create.zoneDone") : t("screens.create.zoneChange")}
          </Button>
        </div>
        {languageOpen ? (
          <div id={languageId} className={styles.languageKeys}>
            <LanguageControl size="sm" />
          </div>
        ) : null}

        <div className={authStyles.start}>
          <span className={authStyles.press} aria-hidden="true">
            {t("screens.signIn.press")}
          </span>
          <Button type="submit" variant="primary" size="lg" block aria-disabled={create.isPending || undefined}>
            {t("screens.create.submit")}
          </Button>
        </div>
      </form>

      <p className={authStyles.help}>
        <Trans i18nKey="screens.create.haveAccount" components={{ signin: <Link className={authStyles.link} to="/signin" /> }} />
      </p>
    </AuthLayout>
  );
}
