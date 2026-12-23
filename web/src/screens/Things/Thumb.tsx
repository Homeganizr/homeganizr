import { useState } from "react";
import { pictureUrl, type Picture } from "../../pictures/queries";
import styles from "./Picture.module.css";

const noPicture = "M3 5h10v8H3zM5 3h6v2H5zM5 7v4h6V7z";

/** The small picture at the start of a row. The name stands next to it, so it says nothing of its own. */
export function Thumb({ picture }: { picture?: Picture }) {
  const [broken, setBroken] = useState<string | null>(null);
  const shown = picture && picture.id !== broken;
  return (
    <span className={shown ? styles.thumb : `${styles.thumb} ${styles.thumbNone}`}>
      {shown ? (
        <img src={pictureUrl(picture, "small")} alt="" loading="lazy" onError={() => setBroken(picture.id)} />
      ) : (
        <svg viewBox="0 0 16 16" aria-hidden="true">
          <path fillRule="evenodd" d={noPicture} />
        </svg>
      )}
    </span>
  );
}
