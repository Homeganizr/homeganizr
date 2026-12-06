import { useEffect } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { useMe } from "../session/session";
import { openLiveConnection } from "./connection";

/**
 * Keeps the live connection open while a member is signed in, and only then: it follows the `me` query, so signing out
 * (or the server saying the session ended) closes it. Mount once.
 */
export function useLiveConnection() {
  const queryClient = useQueryClient();
  const memberId = useMe().data?.member.id;
  useEffect(() => {
    if (!memberId) return;
    return openLiveConnection(queryClient).close;
  }, [memberId, queryClient]);
}
