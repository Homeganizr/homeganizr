import { QueryClient } from "@tanstack/react-query";
import { memberKey } from "../lib/queryKeys";
import { sam, type Me } from "../test/server";
import { roomKeys } from "../rooms/queries";
import { sessionKeys } from "../session/queries";
import { applyMessage, type WSMessage } from "./applyMessage";
import { setServerVersion } from "./version";

vi.mock("./version", () => ({ setServerVersion: vi.fn() }));

const french: Me = { ...sam, member: { ...sam.member, language: "fr" } };
afterEach(() => vi.clearAllMocks());

function setup() {
  const client = new QueryClient();
  client.setQueryData(sessionKeys.me, sam);
  client.setQueryData(memberKey("any", "tasks"), ["private"]);
  return { client, connection: { stop: vi.fn() } };
}

test("hello records the server's version and touches nothing else", () => {
  const { client, connection } = setup();
  applyMessage(client, { type: "hello", version: "v1.2.3" }, connection);
  expect(setServerVersion).toHaveBeenCalledWith("v1.2.3");
  expect(client.getQueryData(sessionKeys.me)).toEqual(sam);
  expect(connection.stop).not.toHaveBeenCalled();
});

test("me.updated replaces the me entry, and again with the same message changes nothing", () => {
  const { client, connection } = setup();
  const message: WSMessage = { type: "me.updated", me: french };
  const entry = () => client.getQueryCache().find({ queryKey: sessionKeys.me })!;
  expect(entry().state.data).toEqual(sam);
  applyMessage(client, message, connection);
  expect(entry().state.data).toEqual(french); // the first delivery did the work
  const { dataUpdateCount, dataUpdatedAt } = entry().state;
  applyMessage(client, message, connection);
  expect(entry().state.data).toEqual(french);
  expect(entry().state).toMatchObject({ dataUpdateCount, dataUpdatedAt }); // the second wrote nothing
  expect(connection.stop).not.toHaveBeenCalled();
  expect(client.getQueryData(memberKey("any", "tasks"))).toEqual(["private"]);
});

test("session.ended stops the connection, drops member data and sets me to null", () => {
  const { client, connection } = setup();
  applyMessage(client, { type: "session.ended" }, connection);
  expect(connection.stop).toHaveBeenCalledTimes(1);
  expect(client.getQueryData(sessionKeys.me)).toBeNull();
  expect(client.getQueryData(memberKey("any", "tasks"))).toBeUndefined();
});

test("a type this build does not handle throws instead of being dropped silently", () => {
  const { client, connection } = setup();
  expect(() => applyMessage(client, { type: "unknown" } as unknown as WSMessage, connection)).toThrow("unhandled live message");
});

test("rooms.changed replaces the list, and again with the same message changes nothing", () => {
  const { client, connection } = setup();
  const kitchen = { id: "0198b000-0000-7000-8000-000000000001", name: "Kitchen" };
  const garage = { id: "0198b000-0000-7000-8000-000000000002", name: "Garage" };
  client.setQueryData(roomKeys.list, [kitchen]);
  const message: WSMessage = { type: "rooms.changed", rooms: [garage, kitchen] };
  applyMessage(client, message, connection);
  expect(client.getQueryData(roomKeys.list)).toEqual([garage, kitchen]);
  applyMessage(client, message, connection);
  expect(client.getQueryData(roomKeys.list)).toEqual([garage, kitchen]);
  expect(client.getQueryData(sessionKeys.me)).toEqual(sam);
});
