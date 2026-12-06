// Settings for @hey-api/openapi-ts, used by scripts/generate.sh. Only its Zod plugin runs: the client, the SDK and the
// types come from openapi-typescript and openapi-fetch. `definitions: true` makes one schema per component, and a
// true z.discriminatedUnion for each union that has a discriminator (WSMessage).
export default {
  input: "../api/openapi.yaml",
  output: {
    path: "src/api/gen",
    clean: false, // schema.d.ts lives in the same directory
  },
  plugins: [{ name: "zod", definitions: true, compatibilityVersion: "mini" }],
};
