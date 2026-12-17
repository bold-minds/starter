import { defineConfig } from "@playwright/test";
import { defineBddConfig } from "playwright-bdd";

// Every test that runs against the whole app in Docker Compose, in TypeScript with Playwright; its paths are from this
// folder. Behavior tests: behavior/*.feature, each scenario's Given/When/Then as its story words it, their steps in
// behavior/steps/*.ts (playwright-bdd). E2E tests, journeys through the app: e2e/*.spec.ts. Chaos tests, the app with
// a part of it failing on purpose: chaos/*.spec.ts. A test drives the browser, calls the server's API with
// Playwright's request client, or both, and takes all it needs from programs.ts. All of them run headless against
// copies of the app, which Docker Compose starts from ../compose.yaml (`task behavior`, `task e2e` and `task chaos`
// bring them up and down): the config starts nothing. Every test runs side by side with the others, one worker per
// copy (COPIES), and starts from its worker's copy restarted on empty data: programs.ts does both.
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
        features: "behavior/*.feature",
        steps: ["behavior/steps/*.ts", "programs.ts"],
      }),
    },
    { name: "e2e", testDir: "e2e" },
    { name: "chaos", testDir: "chaos" },
  ],
});
