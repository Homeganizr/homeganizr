import { EmptyState } from "../components/EmptyState/EmptyState";
import { PageHead, type PageHeadProps } from "./PageHead";

/** A screen that exists in the shell but has no behaviour yet. Shows no task data. */
export function Placeholder(props: PageHeadProps) {
  return (
    <>
      <PageHead eyebrow="Placeholder" {...props} />
      <EmptyState page title="Coming soon">
        This screen is not built yet.
      </EmptyState>
    </>
  );
}
