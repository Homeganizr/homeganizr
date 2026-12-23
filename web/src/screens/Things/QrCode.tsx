import { encode } from "uqr";

/** The quiet zone around a QR code, in modules: what the standard asks, so that a scanner finds it. */
const quietZone = 4;

/**
 * The code of `text`, drawn on the device as inline SVG: nothing is fetched and no one else sees the text. Each dark
 * module is a square of one unit; the colours come from the style sheet.
 */
export function QrCode({ text, label, className }: { text: string; label: string; className?: string }) {
  const { data, size } = encode(text, { ecc: "M", border: quietZone });
  const modules = data.flatMap((row, y) => row.flatMap((dark, x) => (dark ? [`M${x} ${y}h1v1h-1z`] : []))).join("");
  return (
    <svg
      className={className}
      viewBox={`0 0 ${size} ${size}`}
      role="img"
      aria-label={label}
      shapeRendering="crispEdges"
    >
      <path d={modules} />
    </svg>
  );
}
