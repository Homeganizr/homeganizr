import { useEffect, useMemo } from "react";
import { useTranslation } from "react-i18next";
import { largeCopy, useItemPicture } from "../../pictures/queries";
import type { Item } from "../../items/queries";
import { PictureField } from "./PictureField";
import styles from "./Picture.module.css";

type Props = {
  /** The saved item, or null for a new one, whose picture is held until the first save. */
  stored: Item | null;
  /** The name as typed, for the words. */
  name: string;
  chosen: File | null;
  onChoose: (file: File | null) => void;
  say: (text: string) => void;
  firstNote?: string;
  /** A new item is being saved with the picture as it was at the press. */
  locked?: boolean;
  isLocked?: () => boolean;
};

export function ItemPicture({ stored, name, chosen, onChoose, say, firstNote, locked, isLocked }: Props) {
  const { t } = useTranslation();
  const { set, remove } = useItemPicture();
  const preview = useMemo(() => (chosen ? URL.createObjectURL(chosen) : undefined), [chosen]);
  useEffect(() => (preview ? () => URL.revokeObjectURL(preview) : undefined), [preview]);
  const picture = stored?.picture;

  if (!stored) {
    return (
      <>
        <PictureField
          name={name.trim() || t("picture.thisItem")}
          shown={preview ? { src: preview } : undefined}
          send={async (file) => onChoose(file)}
          remove={async () => onChoose(null)}
          confirmRemove={false}
          chosenText={t("picture.chosen")}
          say={say}
          locked={locked}
          isLocked={isLocked}
        />
        {chosen ? <p className={styles.hint}>{t("picture.chosen")}</p> : null}
      </>
    );
  }
  return (
    <PictureField
      name={stored.name}
      shown={largeCopy(picture)}
      send={(file) => set({ itemId: stored.id, file })}
      remove={() => remove(stored.id)}
      say={say}
      firstNote={firstNote}
    />
  );
}
