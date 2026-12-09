import { useEffect, useMemo } from "react";
import { useSearchParams } from "react-router";
import { useAnnouncer } from "../screens/House/useAnnouncer";
import { useMembers } from "../members/queries";
import { useRooms } from "../rooms/queries";
import { useMe } from "../session/queries";
import { filterFrom, isFiltered, matches, noFilter, withFilter, type Filter, type Filterable } from "./filter";

/**
 * The Who and Room filter of the screen the member is on, read from the address (so that back, reload and a shared link
 * keep it) together with what the household has.
 *
 * - An address that asks for something that cannot be (an unreadable value, the member's own id, a member or room that
 *   does not exist) is rewritten to what it means, replacing its history entry. "Does not exist" is only decided once that
 *   list has been read: while it loads, or if its read failed, the filter stays as asked.
 * - `choose` writes a choice as a new history entry, so that back undoes one choice.
 */
export function useFilter() {
  const [params, setParams] = useSearchParams();
  const own = useMe().data?.member.id;
  const members = useMembers().data;
  const rooms = useRooms().data;
  const memberIds = useMemo(() => members?.map((member) => member.id), [members]);
  const roomIds = useMemo(() => rooms?.map((room) => room.id), [rooms]);
  const filter = useMemo(() => filterFrom(params, { own, members: memberIds, rooms: roomIds }), [params, own, memberIds, roomIds]);

  // Clean the address of anything the filter does not mean, once.
  const clean = withFilter(params, filter).toString();
  const asked = params.toString();
  useEffect(() => {
    if (clean !== asked) setParams(new URLSearchParams(clean), { replace: true });
  }, [clean, asked, setParams]);

  const { say, region } = useAnnouncer();

  return {
    filter,
    params,
    own,
    /** The other members, in the order House lists them (the signed-in member is the "Mine" key). Undefined until read. */
    others: useMemo(() => members?.filter((member) => member.id !== own), [members, own]),
    rooms,
    active: isFiltered(filter),
    matches: (row: Filterable) => matches(filter, row, own),
    choose: (next: Partial<Filter>) => setParams(withFilter(params, { ...filter, ...next })),
    /** Back to everyone and any room: a new history entry, focus on the "Everyone" key, and a polite word for a screen reader. */
    reset: (announcement: string) => {
      setParams(withFilter(params, noFilter));
      cleared(say, announcement);
    },
    /** For a screen that writes its own address: the same focus and announcement as `reset`. */
    cleared: (announcement: string) => cleared(say, announcement),
    /** Draw once on the screen. */
    region,
  };
}

function cleared(say: (text: string) => void, announcement: string) {
  // The screen has one filter panel; its "Everyone" key is where focus goes, since the key that was pressed is gone.
  document.querySelector<HTMLInputElement>('form[data-filters] input[name="who"][value="all"]')?.focus();
  say(announcement);
}
