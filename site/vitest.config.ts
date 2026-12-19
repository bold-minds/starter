import { svelteTesting } from "@testing-library/svelte/vite";
import { getViteConfig } from "astro/config";
// Gives getViteConfig's options the `test` key.
import "vitest/config";

// Two projects. `unit`: src/**/*.test.ts, each beside the code it tests. They run the TypeScript, Astro and Svelte
// code as the browser does: Astro's own Vite setup (so the Svelte integration compiles the components and a test can
// import a .astro file and render it with Astro's container API), jsdom for the document, and the browser resolve
// condition so Svelte hands out its client build. A component's test sits beside it (Foo.astro, Foo.svelte,
// Foo.test.ts; a page's as src/pages/_<page>.test.ts, since Astro makes a route of every file in src/pages/ but one
// whose name starts with _), a snapshot of what it renders plus role-based queries where behaviour matters; an .astro
// component's test starts with `// @vitest-environment node`, because Astro compiles an .astro file for the browser
// under jsdom and refuses to render it. Coverage counts the TypeScript, Astro and Svelte files of src/; the minimum is
// COVERAGE_MIN in the Taskfile, applied by `task coverage`.
// `integration`: integration/**/*.test.ts, the site as a whole, built by `astro build`, through its own server in the
// test's process, in Node. The clock is UTC in both.
export default getViteConfig({
  plugins: [svelteTesting()],
  test: {
    env: { TZ: "UTC" },
    projects: [
      {
        extends: true,
        resolve: { conditions: ["browser"] },
        test: {
          name: "unit",
          environment: "jsdom",
          include: ["src/**/*.test.{ts,js}"],
        },
      },
      {
        extends: true,
        test: {
          name: "integration",
          environment: "node",
          include: ["integration/**/*.test.{ts,js}"],
        },
      },
    ],
    coverage: {
      provider: "v8",
      include: ["src/**/*.{ts,astro,svelte}"],
      exclude: ["src/**/*.test.{ts,js}", "src/env.d.ts"],
    },
  },
});
