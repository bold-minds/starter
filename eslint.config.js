// The lint of the site and of its browser tests in tests/, run from the repo's root by `task lint` with
// --max-warnings 0: ESLint's recommended rules, typescript-eslint's strict type-checked rules, Astro's recommended
// rules for .astro files and Svelte's for .svelte files, reading the same svelte.config.js as the build. It sits at the
// root because ESLint lints no file outside its config's folder, and the site's tests in tests/ are outside site/.
// Types come from site/tsconfig.json, which takes those tests in.
import js from "@eslint/js";
import astro from "eslint-plugin-astro";
import { defineConfig } from "eslint/config";
import svelte from "eslint-plugin-svelte";
import globals from "globals";
import ts from "typescript-eslint";
import svelteConfig from "./site/svelte.config.js";

export default defineConfig(
  {
    ignores: [
      "node_modules/",
      "site/.astro/",
      "site/dist/",
      "site/.features-gen/",
      "site/playwright-report/",
      "site/test-results/",
    ],
  },
  js.configs.recommended,
  ts.configs.strictTypeChecked,
  astro.configs.recommended,
  svelte.configs.recommended,
  {
    languageOptions: {
      globals: globals.browser,
      parserOptions: {
        project: "./site/tsconfig.json",
        tsconfigRootDir: import.meta.dirname,
      },
    },
  },
  {
    files: ["**/*.svelte", "**/*.svelte.ts"],
    languageOptions: {
      parserOptions: {
        parser: ts.parser,
        extraFileExtensions: [".svelte"],
        svelteConfig,
      },
    },
  },
  {
    rules: {
      "max-depth": ["error", 3],
      "max-lines": [
        "error",
        { max: 250, skipBlankLines: true, skipComments: true },
      ],
      "@typescript-eslint/switch-exhaustiveness-check": "error",
      "no-restricted-syntax": [
        "error",
        {
          selector: "TSEnumDeclaration",
          message: "Use a union of string literals, not an enum.",
        },
        {
          selector: "ExportAllDeclaration",
          message:
            "Export each name where it is defined, not through a barrel.",
        },
      ],
    },
  },
  {
    // Astro files are checked for types by `astro check`; the plain JS config files sit outside tsconfig.json.
    files: ["**/*.astro", "**/*.js", "**/*.mjs"],
    extends: [ts.configs.disableTypeChecked],
  },
  {
    // Astro's own env.d.ts pulls its generated types in with a triple-slash reference.
    files: ["**/env.d.ts"],
    rules: { "@typescript-eslint/triple-slash-reference": "off" },
  },
);
