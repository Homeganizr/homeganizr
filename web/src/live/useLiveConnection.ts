import { useEffect } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { useMe, useSessionEpoch } from "../session/queries";
import { openLiveConnection } from "./connection";

/**
 * Keeps the live connection open while a member is signed in, and only then: it follows the `me` query and the
 * session's epoch, so signing out (or the server saying the session ended) closes it, and a new session, even of the
 * same member, has a connection of its own. Mount once.
 */
export function useLiveConnection() {
  const queryClient = useQueryClient();
  const memberId = useMe().data?.member.id;
  const epoch = useSessionEpoch();
  useEffect(() => {
    if (!memberId) return;
    return openLiveConnection(queryClient).close;
  }, [memberId, epoch, queryClient]);
}
