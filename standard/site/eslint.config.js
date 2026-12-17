// The site's lint, run by `task lint` with --max-warnings 0: ESLint's recommended rules, typescript-eslint's
// strict type-checked rules, Astro's recommended rules for .astro files and Svelte's for .svelte files, reading the
// same svelte.config.js as the build.
import js from "@eslint/js";
import astro from "eslint-plugin-astro";
import { defineConfig } from "eslint/config";
import svelte from "eslint-plugin-svelte";
import globals from "globals";
import ts from "typescript-eslint";
import svelteConfig from "./svelte.config.js";

export default defineConfig(
  {
    ignores: [
      ".astro/",
      ".features-gen/",
      "coverage/",
      "dist/",
      "node_modules/",
      "playwright-report/",
      "test-results/",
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
        projectService: true,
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
