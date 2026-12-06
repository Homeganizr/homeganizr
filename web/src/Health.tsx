import { useQuery } from "@tanstack/react-query";
import { useTranslation } from "react-i18next";
import { api } from "./api/client";
import { ServerMessage } from "./api/serverMessage";
import { useLanguage } from "./i18n";
import styles from "./Health.module.css";

/** A quiet footer line that proves the link to the API. */
export function Health() {
  const { t } = useTranslation();
  const language = useLanguage();
  const { data, error, isPending } = useQuery({
    queryKey: ["health", language],
    queryFn: async () => {
      const res = await api.GET("/api/v1/health");
      if (res.error) throw new ServerMessage(res.error.message, res.response.status); // already in our language: the request sent Accept-Language
      if (!res.data) throw new Error("no answer");
      return res.data;
    },
  });

  if (isPending) return <p className={styles.health}>{t("health.checking")}</p>;
  // Only the server's own message goes into the sentence. A browser's error text ("Failed to fetch") is English.
  if (error instanceof ServerMessage) return <p className={styles.health}>{t("health.unavailable", { message: error.message })}</p>;
  if (error) return <p className={styles.health}>{t("health.noAnswer")}</p>;
  return <p className={styles.health}>{t("health.ok", { status: data.status, version: data.version })}</p>;
}
