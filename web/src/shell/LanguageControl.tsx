import { useTranslation } from "react-i18next";
import { SegmentedControl } from "../components/SegmentedControl/SegmentedControl";
import { isLanguage, languageNames, languages, setLanguage, useLanguage } from "../i18n";

/**
 * The language choice: one key per language, each named in its own language. It takes effect at once, without a
 * reload, and is remembered on this device (until members exist, the choice is a device preference).
 */
export function LanguageControl({ size }: { size?: "md" | "sm" }) {
  const { t } = useTranslation();
  const language = useLanguage();
  return (
    <SegmentedControl
      legend={t("language.legend")}
      hideLegend
      name="language"
      size={size}
      value={language}
      onChange={(value) => {
        if (isLanguage(value)) void setLanguage(value);
      }}
      options={languages.map((code) => ({
        value: code,
        label: <span lang={code}>{languageNames[code]}</span>,
      }))}
    />
  );
}
