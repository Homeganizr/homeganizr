import { NewVersionNote } from "../components/NewVersionNote/NewVersionNote";
import { reloadPage } from "../lib/reload";
import { useNewVersion } from "../live/version";

/**
 * The shell's new-version note. The region is always there, empty, so that the line is announced politely when it
 * appears. It shows only when this build and the server are different releases (see live/version.ts).
 */
export function NewVersion() {
  const isNew = useNewVersion();
  return <div role="status">{isNew ? <NewVersionNote onRefresh={reloadPage} /> : null}</div>;
}
