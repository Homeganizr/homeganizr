/** The zone the browser says the person is in, or UTC where it does not say. */
export function browserTimeZone(): string {
  try {
    return Intl.DateTimeFormat().resolvedOptions().timeZone || "UTC";
  } catch {
    return "UTC";
  }
}

/** Where `Intl.supportedValuesOf` does not exist, a short list of common zones stands in. */
const fallbackZones = [
  "Africa/Cairo", "Africa/Johannesburg", "Africa/Lagos", "America/Argentina/Buenos_Aires", "America/Bogota", "America/Chicago",
  "America/Denver", "America/Los_Angeles", "America/Mexico_City", "America/New_York", "America/Sao_Paulo", "America/Toronto",
  "Asia/Dubai", "Asia/Kolkata", "Asia/Shanghai", "Asia/Tokyo", "Australia/Sydney", "Europe/Berlin", "Europe/London", "Europe/Madrid",
  "Europe/Paris", "Pacific/Auckland",
];

/** The zones to choose from, always including `current` and UTC (which some browsers leave out of their list). */
export function timeZoneChoices(current: string): string[] {
  let zones: string[];
  try {
    zones = Intl.supportedValuesOf("timeZone");
  } catch {
    zones = fallbackZones;
  }
  return [...new Set([...zones, "UTC", current])].sort((a, b) => a.localeCompare(b));
}

/**
 * The name of a zone as the time zone line shows it, short enough never to wrap: the city, which is the last part of
 * the IANA name, written with spaces ("America/Argentina/Buenos_Aires" is "Buenos Aires"). A name without a slash, like
 * "UTC", is shown as it is. The picker still lists the full names.
 */
export function zoneCity(zone: string): string {
  return (zone.split("/").at(-1) ?? zone).replaceAll("_", " ");
}
