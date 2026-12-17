# starter

The same start for every app's repo: the commands `task setup`, `task run` and `task validate`, the linters, the tests in Docker Compose, and the GitHub checks that run the same `task validate`. With it come a Go program that starts, answers `/health` and stops on SIGTERM, and an Astro site with Svelte and Tailwind and a first page, each with a unit test. A fresh app passes `task validate` as it comes. Nothing in it says how it was made: an ordinary repo comes out.

appz's skills run it to start an app; it works the same by hand.

## Use

```
bin/start-app <folder> [--program <name>]... [--site <name>]
```

`<folder>` is a git repo, most often with nothing in it but a license. Give at least one `--program` or the `--site`; names are lower case, their words joined by hyphens, such as `chores-program` and `chores-site`. It needs [uv](https://docs.astral.sh/uv/), which fetches the pinned Python. It copies `standard/` into the folder with the names filled in and prints `Added: <path>` or `Kept: <path>` for each file:

- Every app: `Taskfile.yml`, `scripts/checks.sh` and `scripts/programs.sh`, `.github/workflows/checks.yml` and `close-issues.yml`, `.gitignore` and `compose.yaml`.
- With a program: `go.mod` and `go.sum`, `.golangci.yml`, `.dockerignore`, `internal/server/` and `features/runner_test.go`.
- Each program: `cmd/<program>/main.go` with its test, `docker/<program>.Dockerfile`, and its service in `compose.yaml`.
- The site: the folder `<site>/`, with its packages pinned and its lock file, and its service in `compose.yaml`.

The Go module is named after the repo's address on GitHub when its remote `origin` is there, else after the folder.

A file already there is kept. Run it again with another `--program` to add that program: its folder, its Dockerfile and its service, after the services `compose.yaml` has, the one file it changes. `Taskfile.yml` and `checks.yml` name no program or site: they find the programs under `cmd/` and the site by its `astro.config.mjs`.

It exits 1 with one line, and writes nothing, when the folder isn't a git repo, a name is wrong or given twice, a program and the site would share a name, there would be two sites, or neither a program nor a site is given. It installs nothing and calls nothing on the network: `task setup` in the app does that.

## Versions

Releases are git tags. An app records the tag it started from, so what changed here since can be compared with what the app has.

## The site's packages

They are pinned in `standard/site/package.json`, and its lock file is shipped, since npm 10, which comes with Node 22, fails at writing it fresh. `@astrojs/vite-plugin-astro`, a package of astro's own, is held at 0.1.4 by `overrides`: 0.1.5 breaks astro 7.4.14's build (the server can't resolve a `client:load` component). Drop the override when astro is bumped. After changing a package, write the lock again in a site that `start-app` made, then put `__SITE__` back in its two `name` fields and copy it to `standard/site/`:

```
npx -y npm@11.21.3 install --package-lock-only
```

## Checks

`task validate` runs the same checks as CI. You need [Task](https://taskfile.dev) and [uv](https://docs.astral.sh/uv/); uv fetches the pinned Python, ruff and coverage. Each step also runs alone:

- `task lint`: ruff with every rule on, preview rules included (`ruff.toml`). The only rules off clash with another rule or with unittest, or cost more than they give, each with its reason beside it.
- `task unit`: the unit tests of `tools/start_app.py`, `tools/tests/`, each case in `start_app_cases.json` and the files it expects in `start_app_files/`.
- `task coverage`: the tools covered by their unit tests, lines and branches, at least 80%.

CI also runs a trial: it makes a throwaway app with one program and a site, then runs its `task setup` and `task validate`. That needs Go 1.26, Node 22, Docker and Task, and the network.
