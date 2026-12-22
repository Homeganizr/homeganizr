import { act, renderHook } from "@testing-library/react";
import { expect, test } from "vitest";
import { i18n } from "../i18n";
import { useErrorView } from "./useErrorView";

type Props = { isError: boolean; hasData: boolean; message?: string | null };

function setup(initialProps: Props) {
  return renderHook(({ isError, hasData, message = null }: Props) => useErrorView(isError, hasData, message), {
    initialProps,
  });
}

test("keeps the view while a failed read retries without data, and clears it when data lands", () => {
  const { result, rerender } = setup({ isError: true, hasData: false });

  expect(result.current.show).toBe(true); // the first read failed
  rerender({ isError: false, hasData: false }); // the retry is pending again
  expect(result.current.show).toBe(true);
  rerender({ isError: false, hasData: true }); // the retry landed
  expect(result.current.show).toBe(false);
});

test("a pending first read shows loading, and a later failure shows the view", () => {
  const { result, rerender } = setup({ isError: false, hasData: false });

  expect(result.current.show).toBe(false);
  rerender({ isError: true, hasData: false });
  expect(result.current.show).toBe(true);
});

test("a list shown during a refused refresh keeps the error view, and a later success clears it", () => {
  const { result, rerender } = setup({ isError: true, hasData: true });

  expect(result.current.show).toBe(true);
  rerender({ isError: false, hasData: true });
  expect(result.current.show).toBe(false);
});

test("the server's words of the last error stay while the retry is pending, and go when data lands", () => {
  const { result, rerender } = setup({ isError: true, hasData: false, message: "Nothing." });

  expect(result.current.message).toBe("Nothing.");
  rerender({ isError: false, hasData: false, message: null }); // the retry is pending again
  expect(result.current.show).toBe(true);
  expect(result.current.message).toBe("Nothing.");
  rerender({ isError: true, hasData: false, message: "Still nothing." }); // it failed again
  expect(result.current.message).toBe("Still nothing.");
  rerender({ isError: false, hasData: false, message: null });
  expect(result.current.message).toBe("Still nothing.");
  rerender({ isError: false, hasData: true, message: null }); // the retry landed
  expect(result.current.show).toBe(false);
  expect(result.current.message).toBeNull();
});

test("a failure without the server's words is not given words from an earlier one", () => {
  const { result, rerender } = setup({ isError: true, hasData: false, message: "Nothing." });

  rerender({ isError: true, hasData: false, message: null });
  expect(result.current.message).toBeNull();
  rerender({ isError: false, hasData: false, message: null });
  expect(result.current.message).toBeNull();
});

test("the server's words are not handed back after a change of language while the retry is pending", async () => {
  const { result, rerender } = setup({ isError: true, hasData: false, message: "Nothing." });

  await act(async () => {
    await i18n.changeLanguage("fr");
  });
  try {
    rerender({ isError: false, hasData: false, message: null });
    expect(result.current.show).toBe(true);
    expect(result.current.message).toBeNull();
  } finally {
    await act(async () => {
      await i18n.changeLanguage("en");
    });
  }
});
