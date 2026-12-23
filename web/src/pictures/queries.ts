import { useMutation, useQueryClient } from "@tanstack/react-query";
import { api } from "../api/client";
import type { components } from "../api/gen/schema";
import { ensureOk, serverError } from "../api/request";
import { invalidateItems } from "../items/queries";
import { GivenUp } from "../lib/query-client";
import { refreshPlaces } from "../places/queries";
import { startUpload, type Upload } from "./uploads";

export type Picture = components["schemas"]["Picture"];

export const pictureUrl = (picture: Picture, size: "small" | "large") => `/api/v1/pictures/${picture.id}?size=${size}`;

/** What the server takes (the contract's limit). */
export const pictureBytes = 10_000_000;
export const pictureTypes = "image/jpeg,image/png,image/webp";

/**
 * Why a file is not worth sending, or null. A file the browser gives no type for is judged by its name: the server
 * decides from the content in any case.
 */
export function pictureProblem(file: File): "type" | "size" | null {
  const known = file.type ? pictureTypes.split(",").includes(file.type) : /\.(jpe?g|png|webp)$/i.test(file.name);
  if (!known) return "type";
  return file.size > pictureBytes ? "size" : null;
}

/** The file itself is the body: the contract takes its bytes, not JSON and not a form. */
const bytes = (file: File) => ({
  body: file as unknown as string,
  bodySerializer: () => file,
  headers: { "Content-Type": "application/octet-stream" },
});

/** Sends a picture's file as `upload`, which is over as soon as the server has answered. Given up, it is not sent. */
async function sending<T>(upload: Upload, send: (signal: AbortSignal) => Promise<T>) {
  let saved = false;
  try {
    upload.signal.throwIfAborted();
    await send(upload.signal);
    saved = true;
  } catch (error) {
    // Stopped by the app itself: nothing to report as a fault.
    throw upload.signal.aborted ? new GivenUp() : error;
  } finally {
    upload.end(saved);
  }
}

/**
 * A write about a picture. When the server accepted it, the write is over once the lists were read again, so that the
 * screen never shows the old state as if nothing had happened; a failed one is answered at once.
 */
function usePictureWrite<T>(write: (variables: T) => Promise<unknown>, refresh: () => Promise<unknown>) {
  return useMutation({
    mutationFn: write,
    onSuccess: () => refresh(),
    onError: () => void refresh(),
    networkMode: "always",
  }).mutateAsync;
}

export function usePlacePicture(placeId: string) {
  const queryClient = useQueryClient();
  const refresh = () => refreshPlaces(queryClient);
  const write = usePictureWrite(
    ({ file, upload }: { file: File; upload: Upload }) =>
      sending(upload, async (signal) =>
        ensureOk(
          await api.PUT("/api/v1/places/{placeId}/picture", {
            params: { path: { placeId } },
            ...bytes(file),
            signal,
          }),
        ),
      ),
    refresh,
  );
  // Counted as on its way at once, not when the library gets to it.
  const set = (file: File) => write({ file, upload: startUpload(queryClient) });
  const remove = usePictureWrite(async () => {
    const res = await api.DELETE("/api/v1/places/{placeId}/picture", { params: { path: { placeId } } });
    if (res.error !== undefined) throw serverError(res.error, res.response.status);
  }, refresh);
  return { set, remove };
}

/**
 * `set` takes the item's id: a new item has one only once it is saved. Its upload is counted from the press on Save, so
 * it is handed in.
 */
export function useItemPicture() {
  const queryClient = useQueryClient();
  const refresh = () => invalidateItems(queryClient);
  const write = usePictureWrite(
    ({ itemId, file, upload }: { itemId: string; file: File; upload: Upload }) =>
      sending(upload, async (signal) =>
        ensureOk(
          await api.PUT("/api/v1/items/{itemId}/picture", { params: { path: { itemId } }, ...bytes(file), signal }),
        ),
      ),
    refresh,
  );
  const set = ({ itemId, file, upload }: { itemId: string; file: File; upload?: Upload }) =>
    write({ itemId, file, upload: upload ?? startUpload(queryClient) });
  const remove = usePictureWrite(async (itemId: string) => {
    const res = await api.DELETE("/api/v1/items/{itemId}/picture", { params: { path: { itemId } } });
    if (res.error !== undefined) throw serverError(res.error, res.response.status);
  }, refresh);
  return { set, remove };
}

/** The large copy of a picture as a screen shows it. */
export const largeCopy = (picture: Picture | undefined) =>
  picture && { src: pictureUrl(picture, "large"), width: picture.width, height: picture.height };
