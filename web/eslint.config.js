import js from "@eslint/js";
import globals from "globals";
import i18next from "eslint-plugin-i18next";
import reactHooks from "eslint-plugin-react-hooks";
import tseslint from "typescript-eslint";

export default tseslint.config(
  { ignores: ["dist", "node_modules", "src/api/gen", "screenshots", "test-results", "playwright-report"] },
  js.configs.recommended,
  ...tseslint.configs.recommended,
  {
    files: ["**/*.{ts,tsx}"],
    languageOptions: { globals: { ...globals.browser } },
    plugins: { "react-hooks": reactHooks },
    rules: reactHooks.configs.recommended.rules,
  },
  {
    // Everything a person reads goes through i18next. In JSX, a literal string is an error: as text, and in the
    // attributes that carry text (the allow-list below: anything else, like className or variant, is not language).
    // Not language, and allowed: the product name, the pixel-art marks in the Logo, the back arrow and dialog dots.
    // Tests may write literal text.
    files: ["src/**/*.tsx"],
    ignores: ["src/**/*.test.tsx"],
    plugins: { i18next },
    rules: {
      "i18next/no-literal-string": [
        "error",
        {
          framework: "react",
          mode: "jsx-only",
          "should-validate-template": true,
          "jsx-components": { exclude: ["Trans"] },
          "jsx-attributes": {
            include: [
              "title",
              "alt",
              "placeholder",
              "label",
              "legend",
              "hint",
              "eyebrow",
              "sub",
              "note",
              "meta",
              "barLabel",
              "accessibleName",
              "defaultValue",
              "aria-label",
              "aria-description",
              "aria-placeholder",
              "aria-roledescription",
              "aria-valuetext",
            ],
            exclude: [],
          },
          words: {
            exclude: [
              "[0-9!-/:-@\\[-`{-~]+", // digits and ASCII punctuation
              "Homeganizr",
              "HOME",
              "GANIZR",
              "◄",
              "[■ ]+",
              /^\p{Emoji}+$/u,
            ],
          },
        },
      ],
    },
  },
  {
    files: ["scripts/**/*.mjs"],
    languageOptions: { globals: { ...globals.node, document: "readonly" } },
  },
);
