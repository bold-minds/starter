import type { APIRequestContext } from "@playwright/test";
import { execFileSync } from "node:child_process";
import { test as base, createBdd } from "playwright-bdd";

// The app as the tests in this folder meet it: running in Docker Compose. Each Playwright worker owns one copy of it,
// the Compose project `<COMPOSE_PROJECT_NAME>-<the worker's parallelIndex>` that scripts/programs.sh readied (up to
// COPIES copies, one per worker, each started by its first test's `up`; see ../compose.yaml). Before each test the
// worker restarts its copy on empty data, then asks where each service listens (a restart publishes it on a new port).
// A test gets both addresses, so it can drive the browser, call the API, or both:
//   page, baseURL  the browser, its relative addresses on the site;
//   api            Playwright's request client, its relative addresses on the server program;
//   site, server   each one's address, http://127.0.0.1:<port>.
// A test takes what it needs from here: a spec `test` and `expect`, a step file `Given`, `When` and `Then`, bound to
// this `test` (it extends playwright-bdd's own, as createBdd needs).

export { expect } from "@playwright/test";

// Each service of compose.yaml a test reaches, and the port it listens on in its container.
const services = { site: 4321, server: 8080 } as const;

const compose = (copy: string, ...args: readonly string[]): string =>
  execFileSync("docker", ["compose", "-p", copy, ...args], {
    encoding: "utf8",
    // What it prints shows only in the error, when it fails.
    stdio: "pipe",
  });

const address = (copy: string, service: keyof typeof services): string =>
  `http://${compose(copy, "port", service, String(services[service])).trim()}`;

interface App {
  copy: string;
  site: string;
  server: string;
  api: APIRequestContext;
}

export const test = base.extend<App>({
  copy: [
    // eslint-disable-next-line no-empty-pattern -- Playwright reads what a fixture needs from this pattern
    async ({}, use, testInfo): Promise<void> => {
      const project = process.env.COMPOSE_PROJECT_NAME ?? "";
      if (project === "") {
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
  site: async ({ copy }, use) => {
    await use(address(copy, "site"));
  },
  server: async ({ copy }, use) => {
    await use(address(copy, "server"));
  },
  baseURL: async ({ site }, use) => {
    await use(site);
  },
  api: async ({ playwright, server }, use) => {
    const api = await playwright.request.newContext({ baseURL: server });
    await use(api);
    await api.dispose();
  },
});

export const { Given, When, Then } = createBdd(test);
