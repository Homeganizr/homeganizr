import { useTranslation } from "react-i18next";
import { Button, ButtonLink } from "../../components/Button/Button";
import { AuthHeading, AuthLayout, authStyles } from "../Auth/AuthLayout";

export function ConfirmationNotice({ title, intro, onRestart }: { title: string; intro: string; onRestart?: () => void }) {
  const { t } = useTranslation();
  const action = t("screens.confirmation.newLink");
  return (
    <AuthLayout variant="compact" headingId="confirmation-notice">
      <AuthHeading id="confirmation-notice" title={title} />
      <p className={[authStyles.intro, authStyles.confirmationIntro].join(" ")}>{intro}</p>
      <div className={authStyles.start}>
        {onRestart ? (
          <Button variant="primary" size="lg" block onClick={onRestart}>{action}</Button>
        ) : (
          <ButtonLink to="/create" variant="primary" size="lg" block>{action}</ButtonLink>
        )}
      </div>
    </AuthLayout>
  );
}
