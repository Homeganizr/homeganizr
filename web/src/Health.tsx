import { useQuery } from "@tanstack/react-query";
import { useTranslation } from "react-i18next";
import { api } from "./api/client";
import { i18n } from "./i18n";
import styles from "./Health.module.css";

/** A quiet footer line that proves the link to the API. */
export function Health() {
  const { t } = useTranslation();
  const { data, error, isPending } = useQuery({
    queryKey: ["health"],
    queryFn: async () => {
      const res = await api.GET("/api/v1/health");
      if (res.error) throw new Error(res.error.message); // already in our language: the request sent Accept-Language
      if (!res.data) throw new Error(i18n.t("health.noAnswer"));
      return res.data;
    },
  });

  if (isPending) return <p className={styles.health}>{t("health.checking")}</p>;
  if (error) return <p className={styles.health}>{t("health.unavailable", { message: error.message })}</p>;
  return <p className={styles.health}>{t("health.ok", { status: data.status, version: data.version })}</p>;
}
