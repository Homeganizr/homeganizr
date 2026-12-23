/** Pixel-style icons on a 16 by 16 grid, from the arcade mockup. */
export const iconPaths = {
  now: { d: "M1 1h14v14H1zM3 3v10h10V3zM6 6h4v4H6z", evenodd: true },
  upcoming: { d: "M1 2h14v13H1zM3 6v7h10V6zM4 0h2v3H4zM10 0h2v3h-2z", evenodd: true },
  tasks: { d: "M1 2h2v2H1zM5 2h10v2H5zM1 7h2v2H1zM5 7h10v2H5zM1 12h2v2H1zM5 12h10v2H5z" },
  things: { d: "M1 1h14v14H1zM3 3v4h10V3zM3 9v4h10V9zM6 4h4v2H6zM6 10h4v2H6z", evenodd: true },
  house: { d: "M8 1l7 6h-2v8H9v-4H7v4H3V7H1z" },
  grip: { d: "M3 1h3v3H3zM10 1h3v3h-3zM3 6h3v3H3zM10 6h3v3h-3zM3 11h3v3H3zM10 11h3v3h-3z" },
  time: { d: "M1 1h14v14H1zM3 3v10h10V3zM7 4h2v4h3v2H7z", evenodd: true },
  add: { d: "M6 1h4v5h5v4h-5v5H6v-5H1V6h5z" },
} as const;

export function Icon({ name }: { name: keyof typeof iconPaths }) {
  const p = iconPaths[name];
  return (
    <svg viewBox="0 0 16 16" aria-hidden="true">
      <path d={p.d} fillRule={"evenodd" in p ? "evenodd" : undefined} />
    </svg>
  );
}
