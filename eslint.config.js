// The lint of the site and of tests/, the tests against the running app, run from the repo's root by `task lint` with
// --max-warnings 0. Every rule is on: ESLint's `all` config for every file, typescript-eslint's `all` for TypeScript,
// and the `all` configs of eslint-plugin-astro and eslint-plugin-svelte, whose Svelte rules read the same
// svelte.config.js as the build. A rule is off or narrowed only below, with the reason beside it. Prettier decides how
// the code is laid out, so a rule about layout that Prettier also decides is off for that reason. The config sits at
// the root because ESLint lints no file outside its config's folder. Types come from site/tsconfig.json and
// tests/tsconfig.json.
import comments from "@eslint-community/eslint-plugin-eslint-comments/configs";
import js from "@eslint/js";
import astro from "eslint-plugin-astro";
import { defineConfig } from "eslint/config";
import svelte from "eslint-plugin-svelte";
import globals from "globals";
import ts from "typescript-eslint";
import svelteConfig from "./site/svelte.config.js";

const typescript = ["**/*.ts", "**/*.astro", "**/*.svelte"];

export default defineConfig(
  {
    ignores: [
      "node_modules/",
      "site/.astro/",
      "site/dist/",
      "tests/.features-gen/",
      "tests/playwright-report/",
      "tests/test-results/",
    ],
  },
  js.configs.all,
  { files: typescript, extends: [ts.configs.all] },
  astro.configs.all,
  // The accessibility rules for .astro files, from eslint-plugin-jsx-a11y-x: the strict config, and the five rules it
  // leaves out or off. A .svelte file gets the Svelte compiler's own accessibility warnings, through the rule
  // svelte/valid-compile.
  astro.configs["jsx-a11y-strict"],
  {
    files: ["**/*.astro"],
    rules: {
      "astro/jsx-a11y/anchor-ambiguous-text": "error",
      "astro/jsx-a11y/control-has-associated-label": "error",
      "astro/jsx-a11y/lang": "error",
      "astro/jsx-a11y/no-aria-hidden-on-focusable": "error",
      "astro/jsx-a11y/prefer-tag-over-role": "error",
    },
  },
  svelte.configs.all,
  // The Svelte plugin's own list of its rules about layout, which Prettier decides.
  svelte.configs.prettier,
  // Comments that turn a rule off: the only kind allowed is `eslint-disable-next-line`, it names its rules, and it says
  // why after `--`. One that turns off nothing is an error too.
  comments.recommended,
  {
    linterOptions: { reportUnusedDisableDirectives: "error" },
    rules: {
      "@eslint-community/eslint-comments/require-description": "error",
      "@eslint-community/eslint-comments/no-use": [
        "error",
        { allow: ["eslint-disable-next-line"] },
      ],
      // Off because it does nothing until it is given rules that no comment may turn off, and there are none.
      "@eslint-community/eslint-comments/no-restricted-disable": "off",
      // Off because the plugin says ESLint's own reportUnusedDisableDirectives, on above, replaces it.
      "@eslint-community/eslint-comments/no-unused-disable": "off",
    },
  },
  {
    languageOptions: {
      globals: globals.browser,
      parserOptions: {
        project: ["./site/tsconfig.json", "./tests/tsconfig.json"],
        tsconfigRootDir: import.meta.dirname,
      },
    },
  },
  {
    // The tests against the running app run in Node, and drive a browser from there.
    files: ["tests/**/*.ts"],
    languageOptions: { globals: globals.node },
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
      // The same limits as the Go lint, and two stricter ones for the site: a block nests at most 3 deep, and a file
      // is at most 250 lines.
      complexity: ["error", { max: 15 }],
      "max-depth": ["error", { max: 3 }],
      "max-lines": [
        "error",
        { max: 250, skipBlankLines: true, skipComments: true },
      ],
      "max-lines-per-function": ["error", { max: 50 }],
      "max-params": ["error", { max: 4 }],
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
      // Each variable gets its own declaration, `const a = 1;` then `const b = 2;`: the rule's default joins them
      // into one, and Prettier then spreads that one over several lines anyway.
      "one-var": ["error", "never"],
      // A comment that goes on from the line above may start in lower case.
      "capitalized-comments": [
        "error",
        "always",
        { ignoreConsecutiveComments: true },
      ],
      // Off because it costs more than it gives: it wants keys in alphabetical order where their order means
      // something, such as a test row's input before what it expects, or `selector` before `message` above.
      "sort-keys": "off",
      // Names inside one import's braces stay sorted, as a person reads them, whatever their case. The order of the
      // import lines is left alone, because this rule orders them by the first name they import rather than by
      // module, and its fix can't move them.
      "sort-imports": [
        "error",
        { ignoreCase: true, ignoreDeclarationSort: true },
      ],
      // A step file of the behavior tests calls playwright-bdd's Given, When and Then, which aren't constructors.
      "new-cap": ["error", { capIsNewExceptions: ["Given", "When", "Then"] }],
      // Vite reads `/* @vite-ignore */` only inside the import() it is about, so that comment stays inline.
      "no-inline-comments": ["error", { ignorePattern: "@vite-ignore" }],
    },
  },
  {
    files: typescript,
    rules: {
      "@typescript-eslint/max-params": ["error", { max: 4 }],
      // The defaults of typescript-eslint, plus three kinds of name the code doesn't choose: a key that names something
      // outside the code, such as the environment variable TZ or a snake_case JSON field of the server's API; a key
      // that needs quotes, such as an HTTP header; and playwright-bdd's step functions, Given, When and Then.
      "@typescript-eslint/naming-convention": [
        "error",
        {
          selector: "default",
          format: ["camelCase"],
          leadingUnderscore: "allow",
          trailingUnderscore: "allow",
        },
        { selector: "import", format: ["camelCase", "PascalCase"] },
        {
          selector: "variable",
          format: ["camelCase", "UPPER_CASE"],
          leadingUnderscore: "allow",
          trailingUnderscore: "allow",
        },
        { selector: "typeLike", format: ["PascalCase"] },
        {
          selector: "objectLiteralProperty",
          format: ["camelCase", "UPPER_CASE", "snake_case"],
        },
        // API fields keep the API's names: the owner's rule. A property of an interface or a type literal may be
        // snake_case, so the type of an API's answer names each field as the API does, such as `due_on`.
        { selector: "typeProperty", format: ["camelCase", "snake_case"] },
        {
          selector: "objectLiteralProperty",
          modifiers: ["requiresQuotes"],
          format: null,
        },
        {
          selector: "variable",
          filter: { regex: "^(Given|When|Then)$", match: true },
          format: null,
        },
      ],
      // API fields keep the API's names: the owner's rule. ESLint's own rule leaves the names of properties to the
      // rule above, so an object such as the zod schema of an API's answer may have snake_case keys. It still checks
      // every other name, such as a variable, a function or a parameter.
      camelcase: ["error", { properties: "never" }],
      // A parameter whose type is inferred, such as a Playwright fixture's, is left alone, and so are the types that
      // libraries hand a function and that can't be made readonly: the fetch Response, and Node's IncomingMessage and
      // ServerResponse.
      "@typescript-eslint/prefer-readonly-parameter-types": [
        "error",
        {
          ignoreInferredTypes: true,
          allow: [
            { from: "lib", name: "Response" },
            {
              from: "package",
              package: "http",
              name: ["IncomingMessage", "ServerResponse"],
            },
          ],
        },
      ],
    },
  },
  {
    // The script of an .astro file is TypeScript, typed by the site's tsconfig.json like the rest of the site.
    files: ["**/*.astro"],
    languageOptions: {
      parserOptions: {
        parser: ts.parser,
        extraFileExtensions: [".astro"],
        project: ["./site/tsconfig.json"],
      },
    },
  },
  {
    // Off in tests because it clashes with how they are written: a test spells out the values it uses and expects,
    // such as port 0 for any free port or the status 404, and a name for each would hide what the test checks.
    // Only the test files: tests/programs.ts and tests/playwright.config.ts still follow the rule.
    files: [
      "**/*.test.ts",
      "tests/behavior/steps/**/*.ts",
      "tests/e2e/**/*.spec.ts",
      "tests/chaos/**/*.spec.ts",
    ],
    rules: { "@typescript-eslint/no-magic-numbers": "off" },
  },
  {
    // Off because it costs more than it gives: it puts an element's attributes in alphabetical order, where the
    // usual order reads better, such as a meta tag's name before its content.
    files: ["**/*.astro"],
    rules: { "astro/sort-attributes": "off" },
  },
  {
    // Astro's own env.d.ts pulls its generated types in with a triple-slash reference.
    files: ["**/env.d.ts"],
    rules: { "@typescript-eslint/triple-slash-reference": "off" },
  },
);
