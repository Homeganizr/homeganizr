import type { Page } from "@playwright/test";

// Test pictures are drawn in the browser while the spec runs, so that no binary file is kept in the repository.

export type Colour = [number, number, number];

/** A drawing of `width` by `height`: the left or top half in one colour, the other half in another. */
async function draw(
  page: Page,
  type: "image/jpeg" | "image/png" | "image/webp",
  width: number,
  height: number,
  split: "columns" | "rows",
  first: Colour,
  second: Colour,
): Promise<Buffer> {
  const url = await page.evaluate(
    ({ type, width, height, split, first, second }) => {
      const canvas = document.createElement("canvas");
      canvas.width = width;
      canvas.height = height;
      const context = canvas.getContext("2d")!;
      context.fillStyle = `rgb(${first.join(",")})`;
      context.fillRect(0, 0, width, height);
      context.fillStyle = `rgb(${second.join(",")})`;
      if (split === "columns") context.fillRect(width / 2, 0, width / 2, height);
      else context.fillRect(0, height / 2, width, height / 2);
      return canvas.toDataURL(type, 0.9);
    },
    { type, width, height, split, first, second },
  );
  return Buffer.from(url.slice(url.indexOf(",") + 1), "base64");
}

export const red: Colour = [220, 30, 30];
export const blue: Colour = [30, 40, 220];
export const green: Colour = [30, 170, 60];

export const plainPicture = (page: Page, first: Colour, second: Colour = first) =>
  draw(page, "image/png", 640, 400, "rows", first, second);

/** A camera's notes: the orientation "turn a quarter to the right", and a place on Earth. */
function exif(): Buffer {
  const tiff = Buffer.alloc(8 + (2 + 2 * 12 + 4) + (2 + 2 * 12 + 4) + 24);
  tiff.write("II", 0, "ascii");
  tiff.writeUInt16LE(42, 2);
  tiff.writeUInt32LE(8, 4);
  let at = 8;
  const directory = (entries: [tag: number, type: number, count: number, value: number][]) => {
    tiff.writeUInt16LE(entries.length, at);
    at += 2;
    for (const [tag, type, count, value] of entries) {
      tiff.writeUInt16LE(tag, at);
      tiff.writeUInt16LE(type, at + 2);
      tiff.writeUInt32LE(count, at + 4);
      tiff.writeUInt32LE(value, at + 8);
      at += 12;
    }
    at += 4;
  };
  const gps = 8 + 2 + 2 * 12 + 4;
  const latitude = gps + 2 + 2 * 12 + 4;
  directory([
    [0x0112, 3, 1, 6],
    [0x8825, 4, 1, gps],
  ]);
  directory([
    [0x0001, 2, 2, "N".charCodeAt(0)],
    [0x0002, 5, 3, latitude],
  ]);
  [48, 1, 51, 1, 30, 1].forEach((part, index) => tiff.writeUInt32LE(part, latitude + 4 * index));
  return segment(Buffer.concat([Buffer.from("Exif\0\0", "binary"), tiff]));
}

/** The same place again as text, the way an editing app writes it (XMP). */
const xmp = () =>
  segment(Buffer.from('http://ns.adobe.com/xap/1.0/\0<x:xmpmeta exif:GPSLatitude="48,51.5N"/>', "binary"));

/** An application segment of a JPEG, the kind that holds notes. */
function segment(body: Buffer): Buffer {
  const head = Buffer.from([0xff, 0xe1, 0, 0]);
  head.writeUInt16BE(body.length + 2, 2);
  return Buffer.concat([head, body]);
}

/**
 * A photo as a phone writes it when held upright: the pixels lie on their side (600 by 400, red on the left, blue on
 * the right) and the notes say to turn them. Upright it is 400 by 600, red above blue.
 */
export async function phonePhoto(page: Page): Promise<Buffer> {
  const jpeg = await draw(page, "image/jpeg", 600, 400, "columns", red, blue);
  return Buffer.concat([jpeg.subarray(0, 2), exif(), xmp(), jpeg.subarray(2)]);
}
