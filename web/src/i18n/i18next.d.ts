import "i18next";
import type en from "../locales/en.json";

/** Types the keys from the English catalogue, so a wrong key is a type error. */
declare module "i18next" {
  interface CustomTypeOptions {
    defaultNS: "translation";
    resources: { translation: typeof en };
  }
}
