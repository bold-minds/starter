# starter

The same start for every app: a Go program and an Astro site with Svelte and Tailwind, both of which start, with every check already in place and passing. The program, Go at the repo's root (`cmd/server/`, with its HTTP server in `internal/`), answers `/health`, takes `-addr` and `-data`, and stops on SIGTERM. The site, in `site/`, has one place for its colours and type and a first page. Each has unit tests beside its code, and integration tests that take it as a whole through its entry points in the test's own process: the program's beside it in `cmd/server/`, started through `run` on a free port (including a request in flight when it stops still getting its answer), the site's in `site/integration/`, served from what `astro build` made. Tests against the whole app running in Docker Compose go in `tests/` at the root, all TypeScript with Playwright: `tests/behavior/` (Gherkin scenarios, with playwright-bdd), `tests/e2e/` (journeys) and `tests/chaos/` (a part of the app failing on purpose). Each test drives the browser on the site, calls the server's API with Playwright's request client, or both: `tests/programs.ts` gives it both addresses; the linters have their rules on; and GitHub runs the same `task validate` on every pull request.

An app starts as a copy of this repo at a tag, for example `git archive v1.0.0 | tar -x -C <app>`. appz's skills make that copy and fit it to the app.

## Run and check it

You need Go 1.26, Node 22, [Task](https://taskfile.dev), and Docker with Compose v2.

- `task setup`: the Go modules and golangci-lint, the site's packages and a browser for its tests.
- `task run`: the program on http://127.0.0.1:8080 and the site on http://localhost:4321, together; Ctrl-C stops both.
- `task validate`: every check, side by side, as CI runs it: `task lint`, `build`, `unit`, `integration`, `behavior`, `e2e` and `coverage`, each also alone. `Taskfile.yml` says where each kind of test goes.

## The packages

What the site builds, runs and unit-tests with is pinned in `site/package.json`; the lint and format packages, with their config (`eslint.config.js`, and Prettier's in `package.json`), and those of `tests/` (Playwright, playwright-bdd, TypeScript) in the root's `package.json`, which holds the site as an npm workspace. The lock file, `.npmrc` (`ignore-scripts=true`: no package runs scripts as it installs) and `node_modules` are at the root, where `tests/` and the root's `eslint.config.js` find them too; `npm ci` runs there. The lock file is kept in the repo, since npm 10, which comes with Node 22, fails at writing it fresh. `@astrojs/vite-plugin-astro`, a package of astro's own, is held at 0.1.4 by `overrides` in the root's `package.json`, the only place npm honours them in a workspace: 0.1.5 breaks astro 7.4.14's build (the server can't resolve a `client:load` component). Drop the override when astro is bumped. After changing a package, write the lock again at the root:

```
npx -y npm@11.21.3 install --package-lock-only
```
