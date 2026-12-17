import { svelteTesting } from "@testing-library/svelte/vite";
import { getViteConfig } from "astro/config";
import "vitest/config"; // gives getViteConfig's options the `test` key

// The unit tests run the TypeScript, Astro and Svelte code as the browser does: Astro's own Vite setup (so the Svelte
// integration compiles the components and a test can import a .astro file and render it with Astro's container API),
// jsdom for the document, and the browser resolve condition so Svelte hands out its client build. A component's test
// sits beside it (Foo.astro, Foo.svelte, Foo.test.ts; a page's as src/pages/_<page>.test.ts, since Astro makes a
// route of every file in src/pages/ but one whose name starts with _), a snapshot of what it renders plus
// role-based queries where behaviour matters; an .astro component's test starts with `// @vitest-environment node`,
// because Astro compiles an .astro file for the browser under jsdom and refuses to render it. The clock is UTC.
// Coverage counts the TypeScript, Astro and Svelte files of src/. The minimum is COVERAGE_MIN in the Taskfile,
// applied by `task coverage`.
export default getViteConfig({
  plugins: [svelteTesting()],
  resolve: { conditions: ["browser"] },
  test: {
    environment: "jsdom",
    include: ["src/**/*.test.{ts,js}"],
    env: { TZ: "UTC" },
    coverage: {
      provider: "v8",
      include: ["src/**/*.{ts,astro,svelte}"],
      exclude: ["src/**/*.test.{ts,js}", "src/env.d.ts"],
    },
  },
});
