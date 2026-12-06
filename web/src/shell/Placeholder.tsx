import type { ReactNode } from "react";
import { useTranslation } from "react-i18next";
import { EmptyState } from "../components/EmptyState/EmptyState";
import { PageHead, type PageHeadProps } from "./PageHead";

/** A screen that exists in the shell but has no behaviour yet. Shows no task data. */
export function Placeholder({ children, ...props }: PageHeadProps & { children?: ReactNode }) {
  const { t } = useTranslation();
  return (
    <>
      <PageHead eyebrow={t("placeholder.eyebrow")} {...props} />
      <EmptyState page title={t("placeholder.title")}>
        {t("placeholder.text")}
      </EmptyState>
      {children}
    </>
  );
}
