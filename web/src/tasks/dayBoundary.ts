const dayMs = 86_400_000;

/** The household's next midnight, or the instant a forward clock change skips over it. */
export function householdClock(timeZone: string) {
  const clock = new Intl.DateTimeFormat("en-US", { timeZone, timeZoneName: "longOffset" });
  function offsetAt(instant: number) {
    const name = clock.formatToParts(instant).find((part) => part.type === "timeZoneName")?.value;
    // A long offset is GMT, or GMT±hh:mm with optional seconds for historical offsets.
    const offset = name?.match(/^GMT([+-])(\d{2}):(\d{2})(?::(\d{2}))?$/);
    if (!offset) return 0;
    const [, sign, hours, minutes, seconds = "0"] = offset;
    return (sign === "-" ? -1 : 1) * (Number(hours) * 3600 + Number(minutes) * 60 + Number(seconds)) * 1000;
  }

  return (now: number, today?: string) => {
    const offset = offsetAt(now);
    const wallMidnight = today ? Date.parse(today) + dayMs : (Math.floor((now + offset) / dayMs) + 1) * dayMs;
    const midnight = wallMidnight - offset;
    if (midnight <= now || offsetAt(midnight) === offset) return midnight;

    // Find the offset change between now and midnight. Within this window there is at most one transition.
    // If it happens after the first midnight (as in a rollback across midnight), we already returned that midnight.
    let before = Math.floor(now);
    let after = midnight;
    while (after - before > 1) {
      const middle = Math.floor((before + after) / 2);
      if (offsetAt(middle) === offset) before = middle;
      else after = middle;
    }
    return Math.max(after, wallMidnight - offsetAt(after));
  };
}
