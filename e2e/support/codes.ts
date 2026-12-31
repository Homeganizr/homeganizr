import { createHmac } from "node:crypto";

const alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567";

/** The bytes of a key as a person reads it: base32, in groups or not. */
function bytesOf(key: string): Buffer {
  const bits = [...key.replaceAll(" ", "")]
    .map((letter) => alphabet.indexOf(letter).toString(2).padStart(5, "0"))
    .join("");
  return Buffer.from(bits.match(/.{8}/g)!.map((byte) => parseInt(byte, 2)));
}

/**
 * An authenticator app that holds `key`. Each call gives a code that it did not give before, as the server takes none twice:
 * first the one of now, then the next one, which the server takes too, for a clock that is a little off. A third code has
 * to wait for its time: use a recovery code instead.
 */
export function authenticator(key: string) {
  const secret = bytesOf(key);
  let last = 0;
  return async (): Promise<string> => {
    const now = () => Math.floor(Date.now() / 30_000);
    const step = Math.max(last + 1, now());
    while (step > now() + 1) await new Promise((resolve) => setTimeout(resolve, 500));
    last = step;
    const counter = Buffer.alloc(8);
    counter.writeBigUInt64BE(BigInt(step));
    const sum = createHmac("sha1", secret).update(counter).digest();
    const number = sum.readUInt32BE(sum[19]! & 15) & 0x7fffffff;
    return String(number % 1_000_000).padStart(6, "0");
  };
}
