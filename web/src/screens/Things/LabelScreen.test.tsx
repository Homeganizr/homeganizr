import { act, screen, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import jsQR from "jsqr";
import { FakeWebSocket } from "../../test/fakeWebSocket";
import { json, mockSession, renderApp, sam, testHome } from "../../test/server";

const id = (n: number) => `0198b000-0000-7000-8000-00000000000${n}`;
const garage = { id: id(2), name: "Garage", parent_id: testHome.id };
const cupboard = { id: id(3), name: "Cupboard", parent_id: garage.id };
const house = [testHome, garage, cupboard];

let server: ReturnType<typeof mockSession>;
beforeEach(() => FakeWebSocket.all.splice(0));
afterEach(() => server.restore());

async function open(path: string, places = house) {
  const state = { places };
  server = mockSession(sam, { "GET /api/v1/places": () => json(200, state.places) });
  return { state, user: userEvent.setup(), ...renderApp(path) };
}

/** Draws the code's squares into pixels, as a camera would see them, and reads them. */
function decode(svg: Element) {
  const [, , size] = svg.getAttribute("viewBox")!.split(" ").map(Number) as [number, number, number];
  const scale = 4;
  const side = size * scale;
  const pixels = new Uint8ClampedArray(side * side * 4).fill(255);
  const squares = [
    ...svg
      .querySelector("path")!
      .getAttribute("d")!
      .matchAll(/M(\d+) (\d+)h1v1h-1z/g),
  ];
  for (const [, x, y] of squares) {
    // The standard's quiet zone: nothing is dark within four modules of an edge.
    for (const at of [Number(x), Number(y)]) {
      expect(at).toBeGreaterThanOrEqual(4);
      expect(at).toBeLessThan(size - 4);
    }
    for (let dy = 0; dy < scale; dy++)
      for (let dx = 0; dx < scale; dx++) {
        const i = ((Number(y) * scale + dy) * side + Number(x) * scale + dx) * 4;
        pixels.fill(0, i, i + 3);
      }
  }
  return jsQR(pixels, side, side)?.data;
}

test("the label shows the name, the path and a code that holds exactly the place's address", async () => {
  await open(`/things/${cupboard.id}/label`);
  expect(await screen.findByRole("heading", { level: 2, name: "Cupboard" })).toBeVisible();
  expect(screen.getByRole("heading", { level: 1, name: "Print label" })).toBeVisible();
  const label = screen.getByRole("heading", { level: 2 }).parentElement!;
  expect(label).toHaveAttribute("data-print-label");
  for (const step of ["Home", "Garage"]) expect(within(label).getByText(step)).toBeVisible();
  expect(decode(within(label).getByRole("img", { name: "QR code that opens this place" }))).toBe(
    `${window.location.origin}/things/${cupboard.id}`,
  );
  expect(screen.getByRole("link", { name: "Cupboard" })).toHaveAttribute("href", `/things/${cupboard.id}`);
});

test("Print asks the browser to print", async () => {
  const print = vi.spyOn(window, "print").mockImplementation(() => undefined);
  const { user } = await open(`/things/${cupboard.id}/label`);
  await user.click(await screen.findByRole("button", { name: "Print" }));
  expect(print).toHaveBeenCalledTimes(1);
  print.mockRestore();
});

test("the place page leads to its label", async () => {
  const { user, location } = await open(`/things/${cupboard.id}`);
  await user.click(await screen.findByRole("link", { name: "Print label" }));
  expect(location()).toBe(`/things/${cupboard.id}/label`);
});

test("a place that is unknown, or deleted meanwhile, shows only that it is not here", async () => {
  const { state } = await open(`/things/${cupboard.id}/label`);
  await screen.findByRole("button", { name: "Print" });
  state.places = [testHome, garage];
  const socket = FakeWebSocket.all[0]!;
  act(() => socket.open());
  act(() => socket.receive({ type: "places.changed" }));
  expect(await screen.findByRole("heading", { level: 1, name: "This place isn't here any more." })).toBeVisible();
  expect(screen.queryByRole("img")).toBeNull();
  expect(screen.queryByRole("button", { name: "Print" })).toBeNull();
  expect(screen.queryByRole("link", { name: "Cupboard" })).toBeNull();
});

test("another household's place is the same as one that does not exist", async () => {
  await open(`/things/${id(9)}/label`);
  expect(await screen.findByRole("heading", { level: 1, name: "This place isn't here any more." })).toBeVisible();
  expect(screen.queryByRole("img")).toBeNull();
});
