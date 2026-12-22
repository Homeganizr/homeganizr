import { useState } from "react";
import { useLanguage } from "../i18n";

/**
 * Whether a screen shows its "could not load" view, and the server's words for it. The view stays while the retry of a
 * first read that failed is on its way: a retried read is "pending" again, and swapping the view for the loading line
 * removes the focused "Try again" key under the member. The words of the last error stay with it, so the title does not
 * turn into the generic line meanwhile. Once the read lands the view goes, and the screen puts focus somewhere that
 * stays.
 *
 * `message` is the server's words for the failure now (null when there are none). It is remembered while the read is in
 * error, and handed back while the retry is pending, unless the language changed since: those words are in the old
 * language, and ours stand in until the retry answers.
 */
export function useErrorView(
  isError: boolean,
  hasData: boolean,
  message: string | null,
): { show: boolean; message: string | null } {
  const language = useLanguage();
  const [last, setLast] = useState<{ failed: boolean; message: string | null; language: string }>({
    failed: false,
    message: null,
    language,
  });
  if (isError && (!last.failed || last.message !== message)) {
    setLast({ failed: true, message, language });
  }
  if (hasData && !isError && last.failed) setLast({ failed: false, message: null, language });
  const retrying = !isError && last.failed && !hasData;
  return {
    show: isError || retrying,
    message: isError ? message : retrying && last.language === language ? last.message : null,
  };
}
