/// <reference types="vitest/config" />
import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";

const backend = process.env.HOMEGANIZR_BACKEND_URL ?? "http://localhost:8080";
// WEB_PORT is set per worktree (mise run worktree:env); 5173 in the main checkout.
const port = Number(process.env.WEB_PORT ?? 5173);
// Strict only when WEB_PORT is set (a worktree owns its port); the main checkout may fall back to the next free one.
const strictPort = process.env.WEB_PORT !== undefined;

export default defineConfig({
  plugins: [react()],
  server: {
    port,
    strictPort,
    proxy: { "/api": backend },
  },
  test: {
    environment: "jsdom",
    globals: true,
    include: ["src/**/*.test.{ts,tsx}"],
    setupFiles: ["./src/test-setup.ts"],
  },
});
