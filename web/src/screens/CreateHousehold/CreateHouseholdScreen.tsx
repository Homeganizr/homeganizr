import { useEffect, useMemo, useRef, useState, type FormEvent } from "react";
import { Trans, useTranslation } from "react-i18next";
import { Link, Navigate } from "react-router";
import { ServerMessage } from "../../api/serverMessage";
import { Button } from "../../components/Button/Button";
import { Select } from "../../components/Select/Select";
import { TextInput } from "../../components/TextInput/TextInput";
import { Heading, Label } from "../../components/Type/Type";
import { languageNames, useLanguage } from "../../i18n";
import { LanguageControl } from "../../shell/LanguageControl";
import { SessionStatus } from "../../session/RequireMember";
import { useCreateHousehold, useHouseholdCreation } from "../../session/session";
import { AuthLayout, authStyles } from "../Auth/AuthLayout";
import styles from "./CreateHouseholdScreen.module.css";
import { browserTimeZone, timeZoneChoices } from "./timeZones";

const zoneId = "create-zone";
const languageId = "create-language";

/** A password is at least this many characters (code points, so an emoji counts once). */
const minPasswordLength = 10;

type Field = "name" | "email" | "password";
/** What the note says; `signIn` adds the link to the sign-in screen (the email already has an account). */
type Note = { text: string; signIn?: boolean };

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

function CreateForm() {
  const { t } = useTranslation();
  const form = useRef<HTMLFormElement>(null);
  const focusZoneWhenOpen = useRef(false);
  const [showPassword, setShowPassword] = useState(false);
  const [note, setNote] = useState<Note | null>(null);
  const [zone, setZone] = useState(browserTimeZone);
  const [zoneOpen, setZoneOpen] = useState(false);
  const [languageOpen, setLanguageOpen] = useState(false);
  const language = useLanguage();
  const zones = useMemo(() => timeZoneChoices(zone), [zone]);
  const create = useCreateHousehold();

  useEffect(() => {
    if (zoneOpen && focusZoneWhenOpen.current) {
      focusZoneWhenOpen.current = false;
      focusZoneSelect();
    }
  }, [zoneOpen]);

  function focusZoneSelect() {
    document.getElementById(zoneId)?.focus();
  }

  function focusField(name: Field) {
    (form.current?.elements.namedItem(name) as HTMLInputElement | null)?.focus();
  }

  function focusZone() {
    if (zoneOpen) {
      focusZoneSelect();
    } else {
      focusZoneWhenOpen.current = true;
      setZoneOpen(true);
    }
  }

  function ask(text: string, field: Field) {
    setNote({ text });
    focusField(field);
  }

  function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const data = new FormData(event.currentTarget);
    const name = String(data.get("name") ?? "").trim();
    const email = String(data.get("email") ?? "").trim();
    const password = String(data.get("password") ?? "");
    if (!name) return ask(t("screens.create.nameMissing"), "name");
    if (!/^[^\s@]+@[^\s@]+$/.test(email)) return ask(t("screens.create.emailInvalid"), "email");
    if ([...password].length < minPasswordLength) return ask(t("screens.create.passwordShort"), "password");
    setNote(null);
    create.mutate(
      { name, email, password, time_zone: zone },
      {
        onError: (error) => {
          // A refusal made on purpose comes in the person's language and is shown as it is; anything else is reported
          // (by the query client) and shown as a plain line.
          if (!(error instanceof ServerMessage) || error.status >= 500) {
            setNote({ text: t("screens.create.unavailable") });
            return;
          }
          if (error.code === "email_in_use") {
            setNote({ text: error.message, signIn: true });
            focusField("email");
          } else if (error.code === "invalid_time_zone") {
            setNote({ text: error.message });
            focusZone();
          } else {
            setNote({ text: error.message });
          }
        },
      },
    );
  }

  return (
    <AuthLayout compact>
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
        <div role="status" className={authStyles.live}>
          {note ? (
            <p className={authStyles.notice}>
              {note.text}
              {note.signIn ? (
                <>
                  {" "}
                  <Link className={authStyles.link} to="/signin">
                    {t("screens.create.signInInstead")}
                  </Link>
                </>
              ) : null}
            </p>
          ) : null}
        </div>
        <TextInput
          label={t("screens.create.name")}
          name="name"
          autoComplete="name"
          placeholder={t("screens.create.namePlaceholder")}
          maxLength={80}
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
        />
        <TextInput
          label={t("screens.signIn.password")}
          type={showPassword ? "text" : "password"}
          name="password"
          autoComplete="new-password"
          hint={t("screens.create.passwordHint")}
          maxLength={256}
          action={
            <Button size="sm" aria-pressed={showPassword} onClick={() => setShowPassword((shown) => !shown)}>
              {showPassword ? t("screens.signIn.hide") : t("screens.signIn.show")}
            </Button>
          }
        />

        <div className={styles.tz}>
          <p className={styles.tzLine}>
            <Trans i18nKey="screens.create.zoneLine" values={{ zone }} components={{ b: <b /> }} />
          </p>
          <Button size="sm" aria-expanded={zoneOpen} onClick={() => setZoneOpen((open) => !open)}>
            {zoneOpen ? t("screens.create.zoneDone") : t("screens.create.zoneChange")}
          </Button>
        </div>
        {zoneOpen ? (
          <div className={styles.picker}>
            <label className={styles.pickerLabel} htmlFor={zoneId}>
              {t("screens.create.zoneLabel")}
            </label>
            <Select id={zoneId} block value={zone} onChange={(event) => setZone(event.target.value)}>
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
          <Button size="sm" aria-expanded={languageOpen} aria-controls={languageId} onClick={() => setLanguageOpen((open) => !open)}>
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
          <Button type="submit" variant="primary" size="lg" block disabled={create.isPending}>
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
