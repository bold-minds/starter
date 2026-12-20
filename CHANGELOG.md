# Changelog

## Unreleased

- Every lint rule is on: all of golangci-lint's linters, govet's analyzers and revive's rules, and the `all` configs of ESLint, typescript-eslint, eslint-plugin-astro and eslint-plugin-svelte. typescript-eslint's rules that need types run on `.astro` files too, and every accessibility rule for `.astro` files is on, from eslint-plugin-jsx-a11y-x. A rule that is off or narrowed has its reason beside it, and the code passes the rest.
- A comment that turns an ESLint rule off has to be `eslint-disable-next-line`, name its rules and say why, which eslint-plugin-eslint-comments checks.
- gci, gofumpt, golines and swaggo format the Go code beside gofmt and goimports. gci groups the imports: the standard library, other modules, then the app's own packages.
- Each test step writes its results to `.checks/` as JSON, and deletes its old ones before it runs. gotestsum, pinned in go.mod as a Go tool, writes Go's. Coverage goes to `coverage.json`, with each side's percent, and the site's coverage check lists the files below the minimum on each measure that is low: lines, statements, functions or branches.
- `task behavior NAME="..."` runs one scenario by its name, and `task e2e` and `task chaos` do the same for a journey or a chaos test. A name no test has fails. When the tests can't be listed at all, it prints the listing's own error.
- The site's lint accepts a snake_case property in an interface or a type literal, and a snake_case key in an object, so the type of an API's answer names each field as the API does. Variables, functions and parameters are still camelCase.
- `task faults` plants one fault of each kind in a copy of the repo and checks that the right step goes red, for that fault's reason. CI runs it when the checks change.
- Go tests are named `Test_[<Type>_]<Function>_[With<Arrangement>_]<Succeeds|Fails>`, so `TestServe_Fails_WithABrokenListener` is now `Test_Serve_WithABrokenListener_Fails`.
- The site's unit test is a `describe` with a `test.for` table, and its case is titled `succeeds: $name`.
- A workflow closes the issues a pull request names when it merges into a branch other than main, because GitHub only does that for main.
- Every pull request starts from the same description: Why, the issue it closes, What and How to check.
- The server's HTTP server is the package `httpserver`, in `internal/httpserver/`, named for what it does, so the program calls `httpserver.Serve`. It was the package `internal`, in `internal/` itself.
- A stop that runs out of time before every request in flight is answered now fails: the server logs why and exits 1. Fiber hands that error only to its `OnPostShutdown` hook, so the server used to exit 0 with the request cut off and nothing logged. `httpserver.Serve` takes how long a stop waits, and the program gives it 8 seconds, less than the 10 `docker stop` waits before its SIGKILL, so the log line and the exit code happen under Docker too.
- `internal/hold` holds an HTTP request open for a test: its `Request` sends the head of a request and returns once the server is waiting for its body. The server's integration test and the HTTP server's unit test of a stop both use it, where each had its own copy.
- The server's integration test of a data folder it can't write is skipped when the tests run as root, as they often do in a container, because root can write to a folder whatever its mode. It is a test of its own now, `Test_Run_WithADataFolderItCantWrite_Fails`, and it failed as root before.
- A behavior, e2e or chaos test left focused with `.only` fails the run, by Playwright's `forbidOnly`, where before it ran alone, skipped the rest and passed. `task faults` plants one.
- `@types/node` is 22.20.8, for the Node 22 the app runs on, in the root's and the site's `package.json`. At 26.6.11 the type check passed code calling a function Node 22 doesn't have, which then failed as it ran. `task faults` plants a call to one, `randomUUIDv7`, in the site and in `tests/`.
- Git ignores `data/`, the folder the server keeps its data in when it isn't given `-data`, and its image's build leaves it out, as both did only for `.data/`, where `task run` puts it. A `git add .` after running the program with its defaults could have committed its data. `task faults` starts each program with no `-data` and checks git ignores a file in the folder it made.
- Every push to main gets its checks and its faults run to the end. All pushes to main shared one concurrency group, so a second merge cancelled the first one's run, and nobody could tell which merge broke main. A new push to a pull request still cancels the run on its last one.
- The README lists all that `task validate` needs on a new computer: a C compiler for Go's race detector, Go's bin folder on the PATH for golangci-lint, Node 22.23.4 or later, which astro needs, bash 4.3 or later, which the scripts need and macOS lacks, and on Linux the browser's system libraries.
- `task run` stops the rest of the app and fails when one part of it stops by itself, such as a program that can't have its port. It used to leave the site running and exit 0 at the end. It runs `scripts/run.sh` now, since Task's own shell has no `wait -n`. `task faults` starts `task run` with a port that can't be one and checks it fails and leaves nothing running. Ctrl-C still stops it cleanly, with exit code 0, also when pressed twice, which `task faults` checks too.
- The journey `task faults` plants checks that the site's first page opens, not what its heading says. It expected the starter's placeholder heading, so the change that put an app's first screen there broke `task faults`, which runs only when the checks change, and it went red later on a pull request that changed something else.

## v0.1.0

- The same start for every app: a Go program that answers `/health` and an Astro site with a first page, with their tests, linters, behavior tests in Docker Compose and GitHub checks, all green under `task validate`.
