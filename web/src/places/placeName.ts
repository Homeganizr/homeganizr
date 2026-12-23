export const nameLimit = 40;

/**
 * A place name as the server keeps it: trimmed, then in Unicode's composed form (NFC). An "é" typed as "e" plus an
 * accent is one character, as on the server.
 */
export const cleanName = (typed: string) => typed.trim().normalize("NFC");

/** The length the server counts: characters (code points) of the cleaned name. */
export const nameLength = (typed: string) => [...cleanName(typed)].length;

/** A name the server would refuse for its length alone: empty once trimmed, or over 40 characters. */
export const badLength = (typed: string) => {
  const length = nameLength(typed);
  return length === 0 || length > nameLimit;
};
