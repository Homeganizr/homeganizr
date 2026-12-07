import { queryOptions, useQuery } from "@tanstack/react-query";
import { api } from "../api/client";
import { ensureOk } from "../api/request";
import type { components } from "../api/gen/schema";
import { memberKey } from "../lib/queryKeys";

export type HouseholdMember = components["schemas"]["HouseholdMember"];

export const memberKeys = {
  /** The household's members, the oldest first. Names and colours are what members chose, so no language ("any"). */
  list: memberKey("any", "members"),
};

export const membersQuery = () =>
  queryOptions({
    queryKey: memberKeys.list,
    queryFn: async ({ signal }): Promise<HouseholdMember[]> => ensureOk(await api.GET("/api/v1/members", { signal })),
    // No live message yet says that members changed: the list is read again each time a screen needs it.
    staleTime: 0,
  });

export const useMembers = () => useQuery(membersQuery());
