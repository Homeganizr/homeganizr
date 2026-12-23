/**
 * A browser gives one server only six connections (HTTP/1.1), shared by all its tabs, and a count is sent `keepalive`,
 * so that closing the window does not cancel it. A `keepalive` request keeps its connection until it is answered, even
 * once aborted. So counts that are never answered could take all six, and nothing else, a sign-out included, would
 * leave the browser.
 *
 * Hence only `countsOnWire` of them are on the wire at once, over all the tabs (Web Locks; one tab's own count where
 * there are none), and none is ever aborted: its place is free only when its connection is. The others wait here.
 */
export const countsOnWire = 4;

type Release = () => void;
type Slots = (given: AbortSignal) => Promise<Release>;

/** Over all the tabs: the first of the places to be free. */
const shared: Slots = (given) =>
  new Promise((resolve, reject) => {
    const others = new AbortController();
    let taken = false;
    const stop = () => others.abort();
    given.addEventListener("abort", stop);
    for (let place = 0; place < countsOnWire; place += 1) {
      navigator.locks
        .request(`homeganizr-count-${place}`, { signal: others.signal }, () => {
          // A second place granted before the others were called off is given back at once.
          if (taken) return;
          taken = true;
          others.abort();
          given.removeEventListener("abort", stop);
          return new Promise<void>((release) => resolve(release));
        })
        .catch((error: unknown) => {
          if (!taken && given.aborted) reject(error);
        });
    }
  });

function ownSlots(): Slots {
  let free = countsOnWire;
  const waiting: (() => void)[] = [];
  const release = () => {
    free += 1;
    waiting.shift()?.();
  };
  return (given) =>
    new Promise((resolve) => {
      const take = () => {
        free -= 1;
        resolve(release);
      };
      if (free > 0) return take();
      waiting.push(take);
      given.addEventListener("abort", () => {
        const at = waiting.indexOf(take);
        if (at >= 0) waiting.splice(at, 1);
      });
    });
}

export function createCountWire() {
  const slots = typeof navigator.locks === "undefined" ? ownSlots() : shared;
  const waiting = new Set<() => void>();
  return {
    /**
     * Sends when there is a place. `given` gives up: what still waits is never sent, and what is on its way is left to
     * run, its answer no longer waited for.
     */
    send<T>(request: () => Promise<T>, given: AbortSignal): Promise<T> {
      let started = false;
      let release: Release | undefined;
      const wanted = new AbortController();
      return new Promise<T>((resolve, reject) => {
        const go = () => {
          if (started) return;
          started = true;
          waiting.delete(go);
          if (!release) wanted.abort();
          const free = () => release?.();
          const answer = request();
          answer.then(free, free);
          answer.then(resolve, reject);
        };
        waiting.add(go);
        given.addEventListener("abort", () => {
          waiting.delete(go);
          wanted.abort();
          reject(new DOMException("No answer in time.", "AbortError"));
        });
        slots(wanted.signal).then(
          (place) => {
            if (started || given.aborted) return place();
            release = place;
            go();
          },
          () => undefined,
        );
      });
    },
    /** The page is going away: there is no later, so all that waits is sent. */
    sendAll() {
      [...waiting].forEach((go) => go());
    },
  };
}
