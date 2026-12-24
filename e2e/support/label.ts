import { createCanvas } from "@napi-rs/canvas";
import jsQR from "jsqr";
import { getDocument } from "pdfjs-dist/legacy/build/pdf.mjs";

/** Draws the one page of a label, as a printer would, and reads its code, as the camera of a phone would. */
export async function readLabel(pdf: Uint8Array): Promise<{ pages: number; words: string; code?: string }> {
  const task = getDocument({ data: pdf, verbosity: 0 });
  try {
    const document = await task.promise;
    const page = await document.getPage(1);
    const viewport = page.getViewport({ scale: 4 });
    const { width, height } = { width: Math.ceil(viewport.width), height: Math.ceil(viewport.height) };
    const canvas = createCanvas(width, height);
    const context = canvas.getContext("2d");
    await page.render({
      canvas: null,
      canvasContext: context as unknown as CanvasRenderingContext2D,
      viewport,
    }).promise;
    const words = (await page.getTextContent()).items.map((item) => ("str" in item ? item.str : "")).join(" ");
    const pixels = context.getImageData(0, 0, width, height).data;
    const code = jsQR(new Uint8ClampedArray(pixels), width, height)?.data;
    return { pages: document.numPages, words, code };
  } finally {
    await task.destroy();
  }
}
