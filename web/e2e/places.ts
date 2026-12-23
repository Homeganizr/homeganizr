import type { APIRequestContext } from "@playwright/test";
import { expect } from "./support";
import { listPlaces } from "./tasks";

/** Makes each of `names` inside the one before it, the first directly under Home; returns their ids, outermost first. */
export async function createPath(request: APIRequestContext, names: string[]): Promise<string[]> {
  let parent = (await listPlaces(request))[0]!.id;
  const ids: string[] = [];
  for (const name of names) {
    const response = await request.post("/api/v1/places", { data: { parent_id: parent, name } });
    expect(response.status(), await response.text()).toBe(201);
    parent = ((await response.json()) as { id: string }).id;
    ids.push(parent);
  }
  return ids;
}
