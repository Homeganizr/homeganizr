import { useId } from "react";
import { useTranslation } from "react-i18next";
import { SectionHeader } from "../../components/SectionHeader/SectionHeader";
import { largeCopy, usePlacePicture } from "../../pictures/queries";
import type { Place } from "../../places/queries";
import { PictureField } from "./PictureField";
import styles from "./Picture.module.css";

type Props = { place: Place; title?: string; say: (text: string) => void };

/** The picture section of a place, Home included. */
export function PlacePicture({ place, title, say }: Props) {
  const headingId = useId();
  const { t } = useTranslation();
  const { set, remove } = usePlacePicture(place.id);
  const picture = place.picture;
  return (
    <section className={styles.section} aria-labelledby={headingId}>
      <SectionHeader id={headingId} title={title ?? t("picture.title")} />
      <PictureField
        key={place.id}
        name={place.name}
        shown={largeCopy(picture)}
        send={set}
        remove={() => remove(undefined)}
        say={say}
      />
    </section>
  );
}
