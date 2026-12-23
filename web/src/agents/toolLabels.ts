import type { TFunction } from "i18next";
import { useTranslation } from "react-i18next";

/**
 * The plain name of every tool of the catalogue, in the language of `t`. The keys are written out one by one, never
 * built from the tool's name, so that the catalogue check can see each is used (and a tool added to the contract has to
 * be added here: `toolLabels.test.ts` fails until it is, in all three languages).
 */
export function toolLabelsFor(t: TFunction): Record<string, string> {
  return {
    complete_occurrence: t("agents.tools.complete_occurrence"),
    create_task: t("agents.tools.create_task"),
    delete_task: t("agents.tools.delete_task"),
    discard_occurrence: t("agents.tools.discard_occurrence"),
    get_me: t("agents.tools.get_me"),
    get_now: t("agents.tools.get_now"),
    get_task: t("agents.tools.get_task"),
    get_upcoming: t("agents.tools.get_upcoming"),
    list_members: t("agents.tools.list_members"),
    list_tasks: t("agents.tools.list_tasks"),
    create_place: t("agents.tools.create_place"),
    delete_place: t("agents.tools.delete_place"),
    list_places: t("agents.tools.list_places"),
    move_place: t("agents.tools.move_place"),
    rename_place: t("agents.tools.rename_place"),
    reorder_places: t("agents.tools.reorder_places"),
    list_items: t("agents.tools.list_items"),
    get_item: t("agents.tools.get_item"),
    create_item: t("agents.tools.create_item"),
    update_item: t("agents.tools.update_item"),
    move_item: t("agents.tools.move_item"),
    delete_item: t("agents.tools.delete_item"),
    change_item_quantity: t("agents.tools.change_item_quantity"),
    search_things: t("agents.tools.search_things"),
    list_expiring_items: t("agents.tools.list_expiring_items"),
    list_low_items: t("agents.tools.list_low_items"),
    set_place_picture: t("agents.tools.set_place_picture"),
    remove_place_picture: t("agents.tools.remove_place_picture"),
    set_item_picture: t("agents.tools.set_item_picture"),
    remove_item_picture: t("agents.tools.remove_item_picture"),
    pause_task: t("agents.tools.pause_task"),
    preview_schedule: t("agents.tools.preview_schedule"),
    resume_task: t("agents.tools.resume_task"),
    undo_occurrence: t("agents.tools.undo_occurrence"),
    update_me: t("agents.tools.update_me"),
    update_task: t("agents.tools.update_task"),
  };
}

/**
 * Returns the plain name of a tool in the member's language. A tool the server knows and this app does not (one added
 * to the app since this build) is shown by its technical name rather than not at all.
 */
export function useToolLabel(): (name: string) => string {
  const { t } = useTranslation();
  const labels = toolLabelsFor(t);
  return (name) => (Object.hasOwn(labels, name) ? labels[name]! : name);
}
