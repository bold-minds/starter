import { execFileSync } from "node:child_process";
import { test as base } from "playwright-bdd";

// The app's programs, for the behavior and e2e tests. Each Playwright worker owns one copy of them: the Compose
// project `<COMPOSE_PROJECT_NAME>-<the worker's parallelIndex>` that scripts/programs.sh readied (up to COPIES copies,
// one per worker, each started by its first test's `up`; see ../compose.yaml). Before each test the worker restarts
// its copy on empty data, then asks where the site listens (a restart publishes it on a new port), and the test's
// baseURL is that address. A test imports `test` from here, never from @playwright/test: the e2e specs import it, the
// steps call `createBdd(test)` (it extends playwright-bdd's own `test`, as createBdd needs).

const compose = (copy: string, ...args: string[]): string =>
  execFileSync("docker", ["compose", "-p", copy, ...args], {
    encoding: "utf8",
    stdio: "pipe", // what it prints shows only in the error, when it fails
  });

export const test = base.extend<{ copy: string }>({
  copy: [
    // eslint-disable-next-line no-empty-pattern -- Playwright reads what a fixture needs from this pattern
    async ({}, use, testInfo) => {
      const project = process.env.COMPOSE_PROJECT_NAME;
      if (!project) {
        throw new Error(
          "no COMPOSE_PROJECT_NAME: run the tests by task or scripts/programs.sh",
        );
      }
      const copy = `${project}-${String(testInfo.parallelIndex)}`;
      compose(copy, "restart", "--timeout", "1");
      compose(copy, "up", "--wait", "--no-build", "--no-recreate");
      await use(copy);
    },
    { auto: true },
  ],
  baseURL: async ({ copy }, use) => {
    await use(`http://${compose(copy, "port", "__SITE__", "4321").trim()}`);
  },
});
