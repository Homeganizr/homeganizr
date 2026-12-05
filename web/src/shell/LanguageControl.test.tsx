import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { MemoryRouter } from "react-router";
import { App } from "../App";
import { i18n } from "../i18n";
import { readStoredLanguage } from "../i18n/languages";

// These tests do not depend on the real French and Spanish catalogues: for their duration the two languages hold
// only the text below (English fills the rest), and the real catalogues are put back afterwards.
const french = { shell: { nav: { now: "Maintenant", house: "Maison" } }, screens: { house: { title: "Maison", sub: "Membres et pièces." } } };
const spanish = { screens: { house: { title: "Casa" } } };
let saved: { fr: object; es: object };

beforeEach(() => {
  saved = {
    fr: structuredClone(i18n.getResourceBundle("fr", "translation") ?? {}),
    es: structuredClone(i18n.getResourceBundle("es", "translation") ?? {}),
  };
  i18n.removeResourceBundle("fr", "translation");
  i18n.removeResourceBundle("es", "translation");
  i18n.addResourceBundle("fr", "translation", french);
  i18n.addResourceBundle("es", "translation", spanish);
});
afterEach(() => {
  i18n.removeResourceBundle("fr", "translation");
  i18n.removeResourceBundle("es", "translation");
  i18n.addResourceBundle("fr", "translation", saved.fr);
  i18n.addResourceBundle("es", "translation", saved.es);
});

function renderAt(path: string) {
  render(
    <QueryClientProvider client={new QueryClient()}>
      <MemoryRouter initialEntries={[path]}>
        <App />
      </MemoryRouter>
    </QueryClientProvider>,
  );
}

test("House offers the three languages, each named in its own language", () => {
  renderAt("/house");
  const group = screen.getByRole("group", { name: "Language" });
  const radios = screen.getAllByRole("radio");
  expect(radios.map((r) => r.closest("label")?.textContent)).toEqual(["English", "Français", "Español"]);
  expect(group.querySelector('[lang="en"]')).toHaveTextContent("English");
  expect(group.querySelector('[lang="fr"]')).toHaveTextContent("Français");
  expect(group.querySelector('[lang="es"]')).toHaveTextContent("Español");
  expect(screen.getByRole("radio", { name: "English" })).toBeChecked();
});

test("choosing a language changes the text at once, without leaving the page, and remembers the choice", async () => {
  const user = userEvent.setup();
  renderAt("/house");
  const nav = screen.getByRole("navigation", { name: "Main" });
  expect(nav).toHaveTextContent("Now");

  await user.click(screen.getByRole("radio", { name: "Français" }));
  expect(screen.getByRole("heading", { level: 1 })).toHaveTextContent("Maison");
  expect(screen.getByRole("navigation", { name: "Main" })).toHaveTextContent("Maintenant");
  expect(document.documentElement).toHaveAttribute("lang", "fr");
  expect(document.title).toBe("Maison · Homeganizr");
  expect(readStoredLanguage()).toBe("fr");
  expect(screen.getByRole("radio", { name: "Français" })).toBeChecked();

  await user.click(screen.getByRole("radio", { name: "Español" }));
  expect(screen.getByRole("heading", { level: 1 })).toHaveTextContent("Casa");
  expect(document.documentElement).toHaveAttribute("lang", "es");
  expect(document.title).toBe("Casa · Homeganizr");
  // a text Spanish does not have yet shows in English
  expect(screen.getByRole("navigation", { name: "Main" })).toHaveTextContent("Now");

  await user.click(screen.getByRole("radio", { name: "English" }));
  expect(screen.getByRole("heading", { level: 1 })).toHaveTextContent("House");
  expect(document.documentElement).toHaveAttribute("lang", "en");
  expect(readStoredLanguage()).toBe("en");
});

test("the keyboard can change the language: arrow keys move the choice", async () => {
  const user = userEvent.setup();
  renderAt("/house");
  screen.getByRole("radio", { name: "English" }).focus();
  await user.keyboard("{ArrowRight}");
  expect(screen.getByRole("radio", { name: "Français" })).toBeChecked();
  expect(document.documentElement).toHaveAttribute("lang", "fr");
});

test("a person who has not signed in can change the language on the sign-in screen", async () => {
  const user = userEvent.setup();
  renderAt("/signin");
  expect(screen.getByRole("radio", { name: "Español" })).toBeInTheDocument();
  await user.click(screen.getByRole("radio", { name: "Français" }));
  expect(document.documentElement).toHaveAttribute("lang", "fr");
});
