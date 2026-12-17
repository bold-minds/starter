import { defineConfig } from "@playwright/test";
import { defineBddConfig } from "playwright-bdd";

// Its paths are from this folder, tests/. Behavior tests: features/*.feature, each scenario's Given/When/Then as its
// story words it, their steps in features/steps/ (playwright-bdd). E2E tests: e2e/*.spec.ts. Both run headless
// against copies of the app's programs, which Docker Compose starts from compose.yaml (`task behavior` and `task e2e`
// bring them up and down): the config starts nothing. Every test runs side by side with the others, one worker per copy (COPIES), and starts from its
// worker's copy restarted on empty data, at that copy's address: programs.ts does both, for every test that imports
// its `test`.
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
        features: "features/*.feature",
        steps: ["features/steps/*.ts", "programs.ts"],
      }),
    },
    { name: "e2e", testDir: "e2e" },
  ],
});
