import { useRef, useState, type FormEvent } from "react";
import { useTranslation } from "react-i18next";
import { Link } from "react-router";
import { ServerMessage } from "../../api/serverMessage";
import { Button } from "../../components/Button/Button";
import { TextInput } from "../../components/TextInput/TextInput";
import { Heading, Label } from "../../components/Type/Type";
import { useHouseholdCreation, useSignIn } from "../../session/session";
import { AuthLayout, authStyles as styles } from "../Auth/AuthLayout";

/** The sign-in screen: the stage, then the panel with the form. */
export function SignInScreen() {
  const { t } = useTranslation();
  const form = useRef<HTMLFormElement>(null);
  const [showPassword, setShowPassword] = useState(false);
  const [note, setNote] = useState<string | null>(null);
  const signIn = useSignIn();
  const creationOpen = useHouseholdCreation().data?.open === true;

  function focusField(name: "email" | "password") {
    (form.current?.elements.namedItem(name) as HTMLInputElement | null)?.focus();
  }

  function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const data = new FormData(event.currentTarget);
    const email = String(data.get("email") ?? "").trim();
    const password = String(data.get("password") ?? "");
    if (!email || !password) {
      setNote(t("screens.signIn.incomplete"));
      focusField(email ? "password" : "email");
      return;
    }
    setNote(null);
    signIn.mutate(
      { email, password },
      {
        onError: (error) => {
          // The server's own words for a refusal (wrong credentials, too many tries); a plain line for anything else.
          setNote(error instanceof ServerMessage && error.status < 500 ? error.message : t("screens.signIn.unavailable"));
          focusField("email");
        },
      },
    );
  }

  return (
    <AuthLayout>
    <Label as="p" tint="yellow">
      {t("screens.signIn.player")}
    </Label>
    <Heading look="h1" className={styles.welcome}>
      {t("screens.signIn.welcome")}
    </Heading>
    <p className={styles.intro}>{t("screens.signIn.intro")}</p>

    <form ref={form} className={styles.form} onSubmit={submit} noValidate>
      <div role="status" className={styles.live}>{note ? <p className={styles.notice}>{note}</p> : null}</div>
      <TextInput
        label={t("screens.signIn.email")}
        type="email"
        name="email"
        autoComplete="username"
        placeholder={t("screens.signIn.emailPlaceholder")}
        autoCapitalize="none"
        spellCheck={false}
      />
      <TextInput
        label={t("screens.signIn.password")}
        type={showPassword ? "text" : "password"}
        name="password"
        autoComplete="current-password"
        action={
          <Button size="sm" aria-pressed={showPassword} onClick={() => setShowPassword((shown) => !shown)}>
            {showPassword ? t("screens.signIn.hide") : t("screens.signIn.show")}
          </Button>
        }
      />
      <div className={styles.start}>
        <span className={styles.press} aria-hidden="true">
          {t("screens.signIn.press")}
        </span>
        <Button type="submit" variant="primary" size="lg" block disabled={signIn.isPending}>
          {t("screens.signIn.title")}
        </Button>
      </div>
    </form>

    <p className={styles.help}>{t("screens.signIn.help")}</p>
    {creationOpen ? (
      <p className={[styles.help, styles.helpAlt].join(" ")}>
        {t("screens.signIn.startPrompt")}{" "}
        <Link className={styles.link} to="/create">
          {t("screens.signIn.startLink")}
        </Link>
      </p>
    ) : null}
    </AuthLayout>
  );
}
