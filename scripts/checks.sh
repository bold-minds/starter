#!/usr/bin/env bash
# The app's checks, the same on a laptop and in CI.
#   scripts/checks.sh <step>...   run these steps: lint build unit integration behavior e2e coverage
# The checks run side by side, and each step is printed whole, in the order asked, once it is done. Side by side: Go's
# lint, its build, its unit tests (then its coverage) and its integration tests; the site's lint, then its build (both
# write Astro's .astro/ folder, so one after the other), then its integration tests (they serve what the build made),
# and its unit tests (then its coverage); and the app's programs, built and started for the behavior tests and then
# the e2e tests, which spread their tests over up to COPIES copies of them, one test per copy at a time
# (scripts/programs.sh says what a copy is).
# Settings come from the environment; the Taskfile passes its vars (`task validate COVERAGE_MIN=85`): COVERAGE_MIN,
# TEST_TIMEOUT, COVERAGE_EXCLUDE (Go paths left out of coverage: wiring) and COPIES.
# A step checks Go when go.mod is at the root, and the site when a folder holds astro.config.mjs and package.json. Go's
# commands name the Go folders, cmd/ and internal/ for the program and tests/ for its behavior and e2e tests, never
# ./..., so they never look in the site's folder. The behavior and e2e steps need Docker with Compose v2 when the repo
# has a compose.yaml.
set -u
cd "$(dirname "$0")/.." || exit 2
# Compose names its images after the project, by default the folder; a folder name like "app_" would give an image
# name Docker refuses, so the project name is the folder's name in lower-case letters, digits and dashes.
export COMPOSE_PROJECT_NAME="${COMPOSE_PROJECT_NAME:-$(basename "$PWD" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9' '-' | sed 's/^-*//; s/-*$//')}"
export COPIES="${COPIES:-4}"
COVERAGE_MIN="${COVERAGE_MIN:-80}" TEST_TIMEOUT="${TEST_TIMEOUT:-10m}"
COVERAGE_EXCLUDE="${COVERAGE_EXCLUDE:-/cmd/}"
SITE="$(compgen -G '*/astro.config.mjs' | head -1)" && SITE="${SITE%/astro.config.mjs}" # the site's folder, or none
# go_dirs <folder>...: each folder that is there, as Go's pattern for it and all below it.
go_dirs() { local d; for d in "$@"; do [ ! -d "$d" ] || echo "./$d/..."; done; }
mapfile -t GO_CODE < <(go_dirs cmd internal) # the program's packages: built, unit tested, covered
mapfile -t GO_ALL < <(go_dirs cmd internal tests) # those and the behavior and e2e tests' Go: linted
STEPS="lint build unit integration behavior e2e coverage"
OUT=.checks # this run's coverage files; gitignored
RUN="$(mktemp -d)" # while the checks run: each part's output (<part>.log) and its tally (<part>.tally)
unit_ran="" site_built="" start="$(date +%s)"

# check <label> <command>...: one check of the part running; its output shown when it fails, its notes (fd 3) always.
check() {
  local label="$1" log notes rc
  shift
  log="$(mktemp)" notes="$(mktemp)"
  if "$@" >"$log" 2>&1 3>"$notes"; then
    rc=0 && echo pass >>"$RUN/$part.tally" && echo "  ✅ $label"
  else
    rc=1 && echo "fail $label (task $step)" >>"$RUN/$part.tally" && echo "  ❌ $label" && sed 's/^/       /' "$log"
  fi
  sed 's/^/     ℹ️  /' "$notes"
  rm -f "$log" "$notes"
  return "$rc"
}
skip() { echo skip >>"$RUN/$part.tally" && echo "  ⏭️  $1: $2"; }
note() { echo "$*" >&3; }

has_go() { [ -f go.mod ]; }
has_site() { [ -n "$SITE" ] && [ -f "$SITE/package.json" ]; }
site() { (cd "$SITE" && "$@"); }
# tagged <tag>: the Go folders' packages with a test file starting `//go:build <tag>`.
tagged() { git ls-files -co --exclude-standard -- 'cmd/*_test.go' 'internal/*_test.go' 'tests/*_test.go' | xargs -r grep -lE "^//go:build .*\b$1\b" | xargs -r -n1 dirname | sort -u | sed 's#^#./#'; }
has_files() { compgen -G "$1" >/dev/null; }

gofmt_clean() { local bad; bad="$(git ls-files -co --exclude-standard -- '*.go' | xargs -r gofmt -l)"; [ -z "$bad" ] || { echo "run gofmt -w on:"; echo "$bad"; return 1; }; }
readme() { [ -f README.md ] || { echo "no README.md: say what the app is and how to start it"; return 1; }; }
NO_SITE="no folder holds astro.config.mjs and package.json"
NO_GO="no go.mod"
# site_lacks <why>: why a check of the site skips: the app has no site, else <why>.
site_lacks() { if has_site; then echo "$1"; else echo "$NO_SITE"; fi; }

lint_go() { if has_go; then check "go: gofmt" gofmt_clean; check "go: golangci-lint" golangci-lint run "${GO_ALL[@]}"; else skip go "$NO_GO"; fi; }
# The site's browser tests in the repo's tests/ folder, those that are there: Prettier formats them, `astro check` types
# them (the site's tsconfig.json takes them in) and ESLint lints them, with the site, from the root's eslint.config.js.
site_tests() { local d; for d in behavior e2e chaos; do [ ! -d "tests/$d/$SITE" ] || echo "tests/$d/$SITE"; done; }
eslint_site() { site npx astro sync && npx eslint eslint.config.js "$SITE" "${tests[@]}" --max-warnings 0; }
lint_site() {
  if has_site; then
    local tests
    mapfile -t tests < <(site_tests)
    check "site: prettier" site npx prettier --check . ../package.json ../eslint.config.js "${tests[@]/#/../}"
    check "site: eslint" eslint_site
  else skip site "$NO_SITE"; fi
}
lint_docs() { check "docs: README.md" readme; }

build_go() { if has_go; then check "go: build" go build "${GO_CODE[@]}"; check "go: go.mod tidy" go mod tidy -diff; else skip go "$NO_GO"; fi; }
build_site() {
  if has_site; then
    check "site: astro check" site npx astro check
    check "site: astro build" site npx astro build && site_built=1
  else skip site "$NO_SITE"; fi
}

go_unit() {
  mkdir -p "$OUT" && go test -race -shuffle=on -timeout "$TEST_TIMEOUT" -covermode=atomic \
    -coverprofile="$OUT/go.out" "${GO_CODE[@]}"
}
site_unit() {
  rm -rf "$OUT/site-coverage" && site npx vitest run --project unit --coverage --coverage.reporter=json-summary \
    --coverage.reporter=text --coverage.reportsDirectory="$PWD/$OUT/site-coverage"
}
site_unit_tests() { has_site && [ -n "$(find "$SITE/src" -name '*.test.ts' 2>/dev/null | head -1)" ]; }
unit_go() { unit_ran=1; if has_go; then check "go: unit tests (race)" go_unit; else skip go "$NO_GO"; fi; }
unit_site() { unit_ran=1; if site_unit_tests; then check "site: unit tests (vitest)" site_unit; else skip site "$(site_lacks "no *.test.ts in $SITE/src")"; fi; }

# Integration tests: one side as a whole, through its entry points, in this process, with no Docker. Go's are the test
# files starting `//go:build integration`, beside the program they start (cmd/<program>/). The site's are
# <site>/integration/*.test.ts, Vitest's `integration` project, run on what `astro build` made: after the build step
# in the same job, or after a build of their own when the step runs alone.
go_integration() { tagged integration | xargs -r go test -race -count=1 -timeout "$TEST_TIMEOUT" -tags integration; }
integration_go() {
  if has_go && [ -n "$(tagged integration)" ]; then check "go: integration tests (race)" go_integration
  else skip go "$(if has_go; then echo "no Go test file starts with //go:build integration"; else echo "$NO_GO"; fi)"; fi
}
site_integration() {
  [ -n "$site_built" ] || site npx astro build >/dev/null 2>&1 || { echo "the site doesn't build: run task build"; return 1; }
  site npx vitest run --project integration
}
integration_site() {
  if has_site && has_files "$SITE/integration/*.test.ts"; then check "site: integration tests (vitest)" site_integration
  else skip site "$(site_lacks "no integration/*.test.ts in $SITE")"; fi
}

# Behavior and e2e tests run against copies of the app's programs, started by Docker Compose from compose.yaml (built
# from their Dockerfiles, waited on until healthy) and taken down after. Each test takes a copy and restarts it on
# empty data (see scripts/programs.sh); no test starts a program. Without a compose.yaml (a command-line app) the
# tests run alone.
has_compose() { [ -f compose.yaml ]; }
programs_up() { touch "$RUN/programs.up" && scripts/programs.sh --up; }
programs_down() { [ ! -e "$RUN/programs.up" ] || scripts/programs.sh --down; rm -f "$RUN/programs.up"; }
trap 'programs_down; rm -rf "$RUN"' EXIT

# go_tagged <tag>: the Go tests of one kind, each test file starting `//go:build <tag>`; one package at a time (-p 1),
# since each spreads its tests over every copy.
go_tagged() { tagged "$1" | xargs -r go test -p 1 -count=1 -v -timeout "$TEST_TIMEOUT" -tags "$1"; }
# Go's behavior tests are .feature files beside a runner, a test file starting `//go:build behavior`, under
# tests/behavior/; without a scenario nothing starts the programs for them.
go_features() { tagged behavior | while read -r d; do compgen -G "$d/*.feature"; done; }
go_behavior_here() { has_go && [ -n "$(go_features)" ]; }
# The site's browser tests are in the repo's tests/ folder, under the site's name.
site_behavior_here() { has_site && has_files "tests/behavior/$SITE/*.feature"; }
behavior_here() { go_behavior_here || site_behavior_here; }
step_behavior() {
  if go_behavior_here; then check "go: behavior tests (godog)" go_tagged behavior
  else skip "go: behavior" "no .feature beside a Go test file that starts with //go:build behavior"; fi
  if site_behavior_here; then
    check "site: behavior tests (playwright-bdd)" site sh -c 'npx bddgen && npx playwright test --project behavior'
  else skip "site: behavior" "$(site_lacks "no tests/behavior/$SITE/*.feature")"; fi
}
go_e2e_here() { has_go && [ -n "$(tagged e2e)" ]; }
site_e2e_here() { has_site && has_files "tests/e2e/$SITE/*.spec.ts"; }
e2e_here() { go_e2e_here || site_e2e_here; }
step_e2e() {
  if go_e2e_here; then check "go: e2e tests" go_tagged e2e
  else skip "go: e2e" "no Go test file starts with //go:build e2e"; fi
  if site_e2e_here; then check "site: e2e tests (playwright)" site npx playwright test --project e2e
  else skip "site: e2e" "$(site_lacks "no tests/e2e/$SITE/*.spec.ts")"; fi
}
# tests <step>...: the behavior and e2e steps asked, one after the other, on the programs' copies, which come up first
# when a step has tests to run on them and go down after.
tests() {
  local s up=1 need=""
  for s in "$@"; do ! "${s}_here" || need=1; done
  if has_compose && [ -n "$need" ]; then
    part=programs step="$1"
    check "compose: programs up" programs_up >"$RUN/programs.log" 2>&1 || up=""
  fi
  for s in "$@"; do
    part="$s" step="$s"
    if [ -n "$up" ] || ! "${s}_here"; then "step_$s"; else skip tests "the programs did not come up"; fi >"$RUN/$s.log" 2>&1
  done
  programs_down
}

# Coverage counts the unit tests; run alone, it runs them first.
coverage_go() {
  if has_go; then check "go: coverage ≥ ${COVERAGE_MIN}%" go_coverage; else skip go "$NO_GO"; fi
}
go_coverage() {
  [ -n "$unit_ran" ] || go_unit >/dev/null 2>&1 || { echo "the unit tests fail: run task unit"; return 1; }
  local counted="$OUT/go-cover.counted" total
  grep -vE "$COVERAGE_EXCLUDE" "$OUT/go.out" >"$counted"
  [ "$(wc -l <"$counted")" -gt 1 ] || { note "no Go statements to count"; return 0; }
  total="$(go tool cover -func="$counted" | awk '/^total:/ { sub("%", "", $3); print $3 }')"
  note "Go coverage ${total}% (needs ${COVERAGE_MIN}%)"
  awk -v t="$total" -v m="$COVERAGE_MIN" 'BEGIN { exit !(t >= m) }' && return 0
  echo "Go coverage ${total}% is below ${COVERAGE_MIN}%. The least-covered functions:"
  go tool cover -func="$counted" | grep -v '^total:' | sort -k3 -n | head -10
  return 1
}
coverage_site() {
  if site_unit_tests; then check "site: coverage ≥ ${COVERAGE_MIN}%" site_coverage; else skip site "$(site_lacks "no *.test.ts in $SITE/src")"; fi
}
site_coverage() {
  [ -n "$unit_ran" ] || site_unit >/dev/null 2>&1 || { echo "the unit tests fail: run task unit"; return 1; }
  # shellcheck disable=SC2016 # the ${...} are JavaScript's template strings, not the shell's
  node -e '
    const t = require(process.argv[1]).total, min = Number(process.argv[2]);
    const low = ["lines", "statements", "functions", "branches"].filter((k) => t[k].pct < min);
    console.log(`site coverage: lines ${t.lines.pct}%, branches ${t.branches.pct}% (needs ${min}% each)`);
    if (low.length) { console.log(`below ${min}%: ${low.join(", ")}`); process.exit(1); }
  ' "$PWD/$OUT/site-coverage/coverage-summary.json" "$COVERAGE_MIN"
}

# A step's parts, in the order printed: what each job runs and logs.
parts() {
  case "$1" in
    lint) echo lint_go lint_site lint_docs ;;
    behavior | e2e) echo programs "$1" ;;
    *) echo "$1_go $1_site" ;;
  esac
}
asked() { case " $ASKED " in *" ${1%_*} "*) return 0 ;; esac; return 1; }
# job <part>...: the parts that were asked, one after the other, in the background, each into $RUN/<part>.log.
job() {
  local p todo=""
  for p in "$@"; do ! asked "$p" || todo="$todo $p"; done
  [ -n "$todo" ] || return 0
  (for part in $todo; do step="${part%_*}" && "$part" >"$RUN/$part.log" 2>&1; done) &
  for p in $todo; do printf -v "pid_$p" %s "$!"; done
}

[ "$#" -gt 0 ] || { echo "usage: scripts/checks.sh <step>... (steps: $STEPS)"; exit 2; }
for step in "$@"; do case " $STEPS " in *" $step "*) ;; *) echo "unknown step: $step (steps: $STEPS)"; exit 2 ;; esac; done
ASKED="$*"
echo "🚀 Checks: $* | coverage min ${COVERAGE_MIN}% | up to ${COPIES} copies of the programs"
job lint_go lint_docs
job build_go
job unit_go coverage_go
job integration_go
job lint_site build_site integration_site
job unit_site coverage_site
asked_tests=""
for step in "$@"; do case "$step" in behavior | e2e) case " $asked_tests " in *" $step "*) ;; *) asked_tests="$asked_tests $step" ;; esac ;; esac; done
if [ -n "$asked_tests" ]; then
  # shellcheck disable=SC2086 # the steps, one word each
  tests $asked_tests >/dev/null 2>&1 &
  for step in $asked_tests programs; do printf -v "pid_$step" %s "$!"; done
fi

for step in "$@"; do
  echo && echo "▶ $step"
  for part in $(parts "$step"); do
    pid="pid_$part" && pid="${!pid:-}"
    [ -z "$pid" ] || wait "$pid" 2>/dev/null
    [ ! -f "$RUN/$part.log" ] || { cat "$RUN/$part.log" && rm "$RUN/$part.log"; } # each part printed once
  done
done
tally() { cat "$RUN"/*.tally 2>/dev/null | grep -c "^$1"; }
passed="$(tally pass)" failed="$(tally fail)" skipped="$(tally skip)"
secs=$(($(date +%s) - start))
echo
echo "📈 Summary: $*"
echo "   ✅ Passed:   $passed"
echo "   ❌ Failed:   $failed"
echo "   ⏭️  Skipped:  $skipped"
echo "   ⏱️  Time:     $((secs / 60))m $((secs % 60))s"
if [ "$failed" -eq 0 ]; then echo "🎉 All checks passed."; else
  echo "💥 Fix these, then run them again:"
  for step in "$@"; do
    for part in $(parts "$step"); do
      [ ! -f "$RUN/$part.tally" ] || sed -n 's/^fail /   ❌ /p' "$RUN/$part.tally" && rm -f "$RUN/$part.tally"
    done
  done
  exit 1
fi
