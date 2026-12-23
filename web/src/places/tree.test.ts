import { matches } from "./search";
import { chainOf, clashOnDelete, heightOf, roomIdOf, roomsOf, withOrders, type Place } from "./tree";

const home: Place = { id: "h", name: "Home" };
const garage: Place = { id: "g", name: "Garage", parent_id: "h" };
const cupboard: Place = { id: "c", name: "Cupboard", parent_id: "g" };
const shelf: Place = { id: "s", name: "Shelf", parent_id: "c" };
const kitchen: Place = { id: "k", name: "Kitchen", parent_id: "h" };
const house = [home, garage, cupboard, shelf, kitchen];

test("rooms are the places directly under Home, and a deeper place belongs to the room above it", () => {
  expect(roomsOf(house)).toEqual([garage, kitchen]);
  expect(chainOf(house, "s")).toEqual([home, garage, cupboard, shelf]);
  expect(roomIdOf(house, "s")).toBe("g");
  expect(roomIdOf(house, "g")).toBe("g");
  expect(roomIdOf(house, "h")).toBe("");
  expect(roomIdOf(house, "gone")).toBe("");
  expect(heightOf(house, "g")).toBe(3);
});

test("an order moves a place with what is inside it, and leaves the other places alone", () => {
  expect(withOrders(house, new Map([["h", ["k", "g"]]]))).toEqual([home, kitchen, garage, cupboard, shelf]);
});

test("a delete clashes when a place inside has the name of a neighbour, ignoring case, and not its own", () => {
  const twin: Place = { id: "t", name: "shelf", parent_id: "g" };
  expect(clashOnDelete([...house, twin], "c")).toEqual(shelf);
  const self: Place = { id: "u", name: "Cupboard", parent_id: "c" };
  expect(clashOnDelete([...house, self], "c")).toBeUndefined();
});

test("a search ignores case and accents and forgives one typing mistake", () => {
  expect(matches("Étagère", "etag")).toBe(true);
  expect(matches("Cupboard", "cupbaord")).toBe(true);
  expect(matches("Cupboard", "kitchen")).toBe(false);
});
