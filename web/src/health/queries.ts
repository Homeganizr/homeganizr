import { queryOptions, useQuery } from "@tanstack/react-query";
import { api } from "../api/client";
import { ServerMessage } from "../api/serverMessage";
import { useLanguage } from "../i18n";
import type { Language } from "../i18n/languages";
import { publicKey } from "../lib/queryKeys";

export const healthKeys = {
  /** Public, and in the language it was asked in: the server's own message arrives in that language. */
  one: (language: Language) => publicKey(language, "health"),
};

export const healthQuery = (language: Language) =>
  queryOptions({
    queryKey: healthKeys.one(language),
    queryFn: async () => {
      const res = await api.GET("/api/v1/health");
      if (res.error) throw new ServerMessage(res.error.message, res.response.status); // already in our language: the request sent Accept-Language
      if (!res.data) throw new Error("no answer");
      return res.data;
    },
  });

/** Whether the API answers, in the current language. */
export function useHealth() {
  return useQuery(healthQuery(useLanguage()));
}
