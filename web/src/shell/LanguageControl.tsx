import { useTranslation } from "react-i18next";
import { SegmentedControl } from "../components/SegmentedControl/SegmentedControl";
import { isLanguage, languageNames, languages, useLanguage } from "../i18n";
import { useChooseLanguage } from "../session/session";

/**
 * The language choice: one key per language, each named in its own language. It takes effect at once, without a
 * reload, and is remembered on this device. For a signed-in member it is also saved on their account.
 */
export function LanguageControl({ size }: { size?: "md" | "sm" }) {
  const { t } = useTranslation();
  const language = useLanguage();
  const choose = useChooseLanguage();
  return (
    <SegmentedControl
      legend={t("language.legend")}
      hideLegend
      name="language"
      size={size}
      value={language}
      onChange={(value) => {
        if (isLanguage(value)) choose(value);
      }}
      options={languages.map((code) => ({
        value: code,
        label: <span lang={code}>{languageNames[code]}</span>,
      }))}
    />
  );
}
