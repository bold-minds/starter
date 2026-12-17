import { defineConfig } from "@playwright/test";
import { defineBddConfig } from "playwright-bdd";

// The site's browser tests, in the repo's tests/ folder. Behavior tests: tests/behavior/site/*.feature, each scenario's
// Given/When/Then as its story words it, their steps in tests/behavior/site/steps/*.ts (playwright-bdd). E2E tests:
// tests/e2e/site/*.spec.ts. A test there takes `test`, `expect` and the step functions from programs.ts, here. Both
// kinds run headless against copies of the app's programs, which Docker Compose starts from compose.yaml (`task
// behavior` and `task e2e` bring them up and down): the config starts nothing. Every test runs side by side with the
// others, one worker per copy (COPIES), and starts from its worker's copy restarted on empty data, at that copy's
// address: programs.ts does both, for every test that uses its `test`.
export default defineConfig({
  outputDir: "test-results",
  reporter: "list",
  fullyParallel: true,
  workers: Number(process.env.COPIES ?? "1"),
  use: {
    headless: true,
  },
  projects: [
    {
      name: "behavior",
      testDir: defineBddConfig({
        featuresRoot: "../tests/behavior/site",
        features: "../tests/behavior/site/*.feature",
        steps: ["../tests/behavior/site/steps/*.ts", "programs.ts"],
      }),
    },
    { name: "e2e", testDir: "../tests/e2e/site" },
  ],
});
