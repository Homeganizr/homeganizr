import { useTranslation } from "react-i18next";
import { useHref, useParams } from "react-router";
import { Button, ButtonLink } from "../../components/Button/Button";
import { PageHead } from "../../shell/PageHead";
import type { Place } from "../../places/queries";
import { chainOf } from "../../places/tree";
import { PlaceLoader } from "./PlaceScreen";
import { QrCode } from "./QrCode";
import styles from "./LabelScreen.module.css";

/** The label of one place, to print and stick on it: a code that opens the place, its name and its path. */
export function LabelScreen() {
  const { placeId = "" } = useParams();
  return <PlaceLoader placeId={placeId}>{(place, places) => <Label place={place} places={places} />}</PlaceLoader>;
}

function Label({ place, places }: { place: Place; places: Place[] }) {
  const { t } = useTranslation();
  // The place page's own address, as this browser knows it: the server's address is never guessed or configured.
  const href = useHref(`/things/${place.id}`);
  const address = `${window.location.origin}${href}`;
  return (
    <>
      <div className={styles.back}>
        <ButtonLink to={`/things/${place.id}`} variant="quiet" size="sm">
          <span aria-hidden="true">◄</span> {place.name}
        </ButtonLink>
      </div>
      <PageHead eyebrow={t("label.eyebrow")} title={t("label.title")} sub={t("label.text")} showAdd={false} look="h1" />
      <div className={styles.sheet} data-print-label="">
        <QrCode className={styles.code} text={address} label={t("label.code")} />
        <h2 className={styles.name}>{place.name}</h2>
        <p className={styles.path}>
          {chainOf(places, place.id).map((step) => (
            <span key={step.id} className={styles.step}>
              {step.name}
            </span>
          ))}
        </p>
      </div>
      <div className={styles.keys}>
        <Button variant="primary" onClick={() => window.print()}>
          {t("label.print")}
        </Button>
      </div>
    </>
  );
}
