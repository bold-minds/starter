# starter

The same start for every app: a Go program and an Astro site with Svelte and Tailwind. Both of them start, and every check is already in place and passing. The program is Go at the repo's root (`cmd/server/`, with its HTTP server in `internal/httpserver/`). It answers `/health`, takes `-addr` and `-data`, and stops on SIGTERM. A stop waits up to 8 seconds for the requests in flight to be answered, less than the 10 `docker stop` gives it before killing it; when time runs out first, the program logs why and exits 1, so a cut-off request never passes for a clean stop. The site, in `site/`, has one place for its colours and type and a first page.

Each side has unit tests beside its code, and integration tests that run it as a whole through its entry points, in the test's own process. The program's integration tests sit beside it in `cmd/server/` and start it through `run` on a free port, including the case where a request is still in flight when it stops and still gets its answer. That test and the HTTP server's own unit test of a stop hold the request open with `internal/hold`, a package for tests that both import. The site's are in `site/integration/` and serve what `astro build` made. Tests against the whole app running in Docker Compose go in `tests/` at the root, all of them TypeScript with Playwright: `tests/behavior/` for Gherkin scenarios (with playwright-bdd), `tests/e2e/` for journeys, and `tests/chaos/` for a part of the app failing on purpose. A test can drive the browser on the site, call the server's API with Playwright's request client, or both, and `tests/programs.ts` gives it both addresses. GitHub runs the same `task validate` on every pull request.

A Go test's name is its parts split by `_`: `Test_[<Type>_]<Function>_[With<Arrangement>_]<Succeeds|Fails>`, such as `Test_New_Succeeds` or `Test_Serve_WithABrokenListener_Fails`. `With<Arrangement>` is there only when the test's Arrange code differs from the other tests of that function and outcome, and each case in a test's table has a name in plain words. A site test is a `describe` for what it tests, with its cases in `test.for` tables titled `succeeds: $name` or `fails: $name`, as in `site/src/pages/_index.test.ts`.

GitHub closes the issues a pull request names (`Closes #N`) only when it merges into main. When a pull request merges into any other branch, such as a milestone's, `.github/workflows/close-issues.yml` closes them. `.github/pull_request_template.md` gives every pull request the same description to fill in: Why, the issue it closes, What and How to check.

An app starts as a copy of this repo at a tag, for example `git archive v1.0.0 | tar -x -C <app>`.

## Run and check it

You need:

- Go 1.26, and a C compiler such as gcc or clang: the Go tests run with the race detector (`-race`), which needs cgo.
- Go's bin folder, `$(go env GOPATH)/bin`, on your PATH: `task setup` installs golangci-lint there.
- Node 22, 22.23.4 or later: astro 7.4.14 needs it.
- [Task](https://taskfile.dev), and Docker with Compose v2.
- bash 4.3 or later, which the scripts need. macOS comes with bash 3.2: `brew install bash`.
- On Linux, the browser's system libraries: run `npx playwright install-deps chromium` once after `task setup` (it installs them with sudo). CI does the same.

Then:

- `task setup` installs the Go modules and golangci-lint, the site's packages, and a browser for the tests.
- `task run` starts the program on http://127.0.0.1:8080 and the site on http://localhost:4321 together. Ctrl-C stops both, and the task exits 0: a stop you asked for is a clean one. When one of them stops by itself, such as a program that can't have its port, the other is stopped too and the task fails, so the app never runs by halves. The program keeps its data in `.data/server/` then; started with no `-data`, it keeps it in `data/`. Git ignores both folders, and the program's image leaves them out.
- `task validate` runs every check side by side, as CI does: `task lint`, `build`, `unit`, `integration`, `behavior`, `e2e`, `chaos` and `coverage`, each of which also runs alone. `Taskfile.yml` says where each kind of test goes.
- `task behavior NAME="<scenario name>"` runs only the scenario with that name, wherever it is. `task e2e NAME=...` and `task chaos NAME=...` do the same for a journey or a chaos test. If no test has that name, the task fails without starting the app. A test left focused with `.only` fails the run instead (Playwright's `forbidOnly`), so it can't quietly skip the others.
- `task faults` checks that the checks catch what they are for. It copies the repo to a temporary folder, plants one fault of each kind there, and checks that the step meant to catch it goes red for that reason: a lint error, a type error, a function newer than Node 22, a failing unit test, a failing scenario, a failing journey, a journey left focused with `.only`, and code no test runs. It takes a few minutes, so it isn't part of `task validate`. CI runs it as its own workflow when the checks change.

## The results

Each test step also writes its results to `.checks/`, which git ignores, so a tool can read them instead of the printed text. A step deletes its old files before it runs, so whatever is there came from the latest run of that step.

| File | What it holds |
|---|---|
| `unit-go.json`, `integration-go.json` | `go test -json`, written by gotestsum, which go.mod pins as a Go tool: one JSON object a line, for each test's start, output and result |
| `unit-site.json`, `integration-site.json` | Vitest's JSON report |
| `behavior.json` | Cucumber JSON: each scenario's name, and each step's result |
| `e2e.json`, `chaos.json` | Playwright's JSON report |
| `coverage.json` | `{"go": 91.2, "site": 88.0}`: the percent of Go's statements and of the site's lines that the unit tests run, or `null` for a side the app doesn't have. The file is missing when a side's coverage couldn't be measured |

## The lint

Every rule is on. `.golangci.yml` starts from all of golangci-lint's linters, with all of govet's analyzers and revive's rules, and the Go code is formatted by gci, gofmt, gofumpt, goimports, golines and swaggo; `golangci-lint fmt` applies them. gci puts the imports in three groups: the standard library, other modules, then the app's own packages. `eslint.config.js` starts from the `all` configs of ESLint, typescript-eslint (whose rules that need types run on `.astro` files too), eslint-plugin-astro and eslint-plugin-svelte. It adds every accessibility rule for `.astro` files, from eslint-plugin-jsx-a11y-x, and eslint-plugin-eslint-comments, which checks the comments that turn a rule off. A rule is off or narrowed only where the config says why, beside it. Prettier decides how the site and the tests are laid out. The limits are 50 lines a function, 400 lines a Go file and 250 a site file, four parameters, and a complexity of 15. JSON fields are snake_case, and Fiber v3 is the only web framework. The site names each field of an API's answer as the API does, so the property of an interface or a type literal, and the key of an object such as a zod schema, may be snake_case, as in `due_on`. Variables, functions and parameters are still camelCase. A `//nolint` or `// eslint-disable-next-line` comment has to name its rule and say why.

## The packages

What the site builds, runs and unit-tests with is pinned in `site/package.json`. The lint and format packages, with their config (`eslint.config.js`, and Prettier's in `package.json`), and the packages of `tests/` (Playwright, playwright-bdd, TypeScript) are pinned in the root's `package.json`, which holds the site as an npm workspace. The lock file, `.npmrc` (`ignore-scripts=true`, so no package runs scripts as it installs) and `node_modules` are at the root, where `tests/` and the root's `eslint.config.js` find them too, and `npm ci` runs there. The lock file is kept in the repo, because npm 10, which comes with Node 22, fails when it writes one fresh. `@astrojs/vite-plugin-astro`, one of astro's own packages, is held at 0.1.4 by `overrides` in the root's `package.json`, the only place npm honours them in a workspace: 0.1.5 breaks astro 7.4.14's build (the server can't resolve a `client:load` component). Drop the override when astro is bumped. `@types/node`, in both `package.json` files, is the newest 22.x, the Node the app runs on, so the type check refuses a function only a later Node has; move it with Node. After changing a package, write the lock again at the root:

```
npx -y npm@11.21.3 install --package-lock-only
```
