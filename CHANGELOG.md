# Changelog

## Unreleased

- Every lint rule is on: all of golangci-lint's linters, govet's analyzers and revive's rules, and the `all` configs of ESLint, typescript-eslint, eslint-plugin-astro and eslint-plugin-svelte. A rule that is off or narrowed has its reason beside it, and the code passes the rest.
- Each test step writes its results to `.checks/` as JSON, and deletes its old ones before it runs. Coverage goes to `coverage.json`, with each side's percent.
- `task behavior NAME="..."` runs one scenario by its name, and `task e2e` and `task chaos` do the same for a journey or a chaos test. A name no test has fails.
- `task faults` plants one fault of each kind in a copy of the repo and checks that the right step goes red. CI runs it when the checks change.

## v0.1.0

- The same start for every app: a Go program that answers `/health` and an Astro site with a first page, with their tests, linters, behavior tests in Docker Compose and GitHub checks, all green under `task validate`.
