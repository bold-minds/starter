#!/usr/bin/env bash
# These are the app's checks, and they run the same way on a laptop and in CI:
#   scripts/checks.sh <step>... [--name <name>]
# The steps are lint, build, unit, integration, behavior, e2e, chaos and coverage. With --name, the behavior, e2e and
# chaos steps run only the scenario, journey or chaos test with that name, wherever it is, and fail when no test has
# it.
#
# The checks run side by side, and each step is printed whole, in the order asked, once it is done. Go's lint, build,
# unit tests and integration tests run side by side, and Go's coverage follows its unit tests. The site's lint runs
# before its build, because both write Astro's .astro/ folder, and its integration tests run after the build, because
# they serve what the build made. The site's unit tests, followed by its coverage, and the lint of tests/ run beside
# all of that. Meanwhile the app is built and started in Docker Compose for the tests in tests/. Its behavior, e2e and
# chaos tests run one kind after the other, and each kind spreads its tests over up to COPIES copies of the app, one
# test per copy at a time. scripts/programs.sh says what a copy is.
#
# Each test step also writes its results to .checks/, which git ignores, as files that other tools can read instead of
# the printed text. A step first deletes the files it writes, so a file there always comes from the latest run of its
# step:
#   unit-go.json, integration-go.json      `go test -json`: one JSON object a line, for each test's start, output, end
#   unit-site.json, integration-site.json  Vitest's JSON report
#   behavior.json                          Cucumber JSON: each scenario's name, and each step's result
#   e2e.json, chaos.json                   Playwright's JSON report
#   coverage.json                          {"go": 91.2, "site": 88.0}: the percent of Go's statements and of the
#                                          site's lines the unit tests run; null for a side the app doesn't have.
#                                          There is no file when a side's coverage couldn't be measured.
# Everything else in .checks/ is the coverage step's working files.
#
# Settings come from the environment, and the Taskfile passes its vars on (`task validate COVERAGE_MIN=85`). They are
# COVERAGE_MIN, TEST_TIMEOUT, COVERAGE_EXCLUDE (the Go paths left out of coverage, which are wiring) and COPIES.
# A step checks Go when go.mod is at the root, the site when a folder has astro.config.mjs and package.json in it, and
# tests/ when it has playwright.config.ts in it. Go's commands name the Go folders, cmd/ and internal/, rather than
# ./..., so that they never look in the site's folder. The behavior, e2e and chaos steps need Docker with Compose v2.
set -u
cd "$(dirname "$0")/.." || exit 2
# Compose names its images after the project, by default the folder; a folder name like "app_" would give an image
# name Docker refuses, so the project name is the folder's name in lower-case letters, digits and dashes.
export COMPOSE_PROJECT_NAME="${COMPOSE_PROJECT_NAME:-$(basename "$PWD" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9' '-' | sed 's/^-*//; s/-*$//')}"
export COPIES="${COPIES:-4}"
COVERAGE_MIN="${COVERAGE_MIN:-80}" TEST_TIMEOUT="${TEST_TIMEOUT:-10m}"
COVERAGE_EXCLUDE="${COVERAGE_EXCLUDE:-/cmd/}"
# SITE is the site's folder, or empty when the app has no site.
SITE="$(compgen -G '*/astro.config.mjs' | head -1)" && SITE="${SITE%/astro.config.mjs}"
# go_dirs <folder>... prints Go's pattern for each folder that exists, which covers the folder and all below it.
go_dirs() { local d; for d in "$@"; do [ ! -d "$d" ] || echo "./$d/..."; done; }
# GO_CODE is the program's packages, which the steps lint, build, test and measure.
mapfile -t GO_CODE < <(go_dirs cmd internal)
STEPS="lint build unit integration behavior e2e chaos coverage"
# PLAYWRIGHT is the config of the tests that run against the running app. They run from the repo's root.
PLAYWRIGHT="tests/playwright.config.ts"
# OUT is the folder this run writes its results to, and git ignores it.
OUT=.checks
# RUN holds each part's output (<part>.log) and its tally (<part>.tally) while the checks run.
RUN="$(mktemp -d)"
unit_ran="" site_built="" start="$(date +%s)"

# check <label> <command>... runs one check of the current part. It shows the command's output when the check fails,
# and its notes, written to file descriptor 3, either way.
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
# tagged <tag> prints the packages in the Go folders that have a test file starting with `//go:build <tag>`.
tagged() { git ls-files -co --exclude-standard -- 'cmd/*_test.go' 'internal/*_test.go' | xargs -r grep -lE "^//go:build .*\b$1\b" | xargs -r -n1 dirname | sort -u | sed 's#^#./#'; }
has_tests() { [ -f "$PLAYWRIGHT" ]; }
has_files() { compgen -G "$1" >/dev/null; }

gofmt_clean() { local bad; bad="$(git ls-files -co --exclude-standard -- '*.go' | xargs -r gofmt -l)"; [ -z "$bad" ] || { echo "run gofmt -w on:"; echo "$bad"; return 1; }; }
readme() { [ -f README.md ] || { echo "no README.md: say what the app is and how to start it"; return 1; }; }
NO_SITE="no folder holds astro.config.mjs and package.json"
NO_GO="no go.mod"
# site_lacks <why> says why a check of the site is skipped: because the app has no site, or else because of <why>.
site_lacks() { if has_site; then echo "$1"; else echo "$NO_SITE"; fi; }

lint_go() { if has_go; then check "go: gofmt" gofmt_clean; check "go: golangci-lint" golangci-lint run "${GO_CODE[@]}"; else skip go "$NO_GO"; fi; }
# The site and tests/ are linted from the root's eslint.config.js and formatted by the Prettier config in the root's
# package.json, both with the root's packages.
eslint_site() { site npx astro sync && npx eslint eslint.config.js "$SITE" --max-warnings 0; }
lint_site() {
  if has_site; then
    check "site: prettier" site npx prettier --check .
    check "site: eslint" eslint_site
  else skip site "$NO_SITE"; fi
}
lint_tests() {
  if has_tests; then
    check "tests: prettier" npx prettier --check package.json eslint.config.js tests
    check "tests: eslint" npx eslint tests --max-warnings 0
    check "tests: tsc" npx tsc -p tests
  else skip tests "no $PLAYWRIGHT"; fi
}
lint_docs() { check "docs: README.md" readme; }

build_go() { if has_go; then check "go: build" go build "${GO_CODE[@]}"; check "go: go.mod tidy" go mod tidy -diff; else skip go "$NO_GO"; fi; }
build_site() {
  if has_site; then
    check "site: astro check" site npx astro check
    check "site: astro build" site npx astro build && site_built=1
  else skip site "$NO_SITE"; fi
}

# gotest <results> <go test's arguments>... runs `go test` through gotestsum, a Go tool that go.mod pins. It prints
# what `go test` prints, and writes `go test -json` to the file <results>.
gotest() {
  local results="$1"
  shift
  go tool gotestsum --format standard-quiet --jsonfile "$results" -- "$@"
}
# vitest <project> <results> <vitest's arguments>... runs one of the site's Vitest projects. It prints what Vitest
# usually prints, and writes Vitest's JSON report to the file <results>.
vitest() {
  local project="$1" results="$2"
  shift 2
  site npx vitest run --project "$project" --reporter=default --reporter=json --outputFile.json="$PWD/$results" "$@"
}

go_unit() {
  gotest "$OUT/unit-go.json" -race -shuffle=on -timeout "$TEST_TIMEOUT" -covermode=atomic \
    -coverprofile="$OUT/go.out" "${GO_CODE[@]}"
}
site_unit() {
  rm -rf "$OUT/site-coverage" && vitest unit "$OUT/unit-site.json" --coverage --coverage.reporter=json-summary \
    --coverage.reporter=text --coverage.reportsDirectory="$PWD/$OUT/site-coverage"
}
site_unit_tests() { has_site && [ -n "$(find "$SITE/src" -name '*.test.ts' 2>/dev/null | head -1)" ]; }
unit_go() { unit_ran=1; if has_go; then check "go: unit tests (race)" go_unit; else skip go "$NO_GO"; fi; }
unit_site() { unit_ran=1; if site_unit_tests; then check "site: unit tests (vitest)" site_unit; else skip site "$(site_lacks "no *.test.ts in $SITE/src")"; fi; }

# An integration test runs one side as a whole, through its entry points, in the test's own process and with no
# Docker. Go's are the test files that start with `//go:build integration`, beside the program they start
# (cmd/<program>/). The site's are <site>/integration/*.test.ts, Vitest's `integration` project, and they run on what
# `astro build` made. They follow the build step in the same job, or build the site themselves when the step runs
# alone.
go_integration() {
  local packages
  mapfile -t packages < <(tagged integration)
  gotest "$OUT/integration-go.json" -race -count=1 -timeout "$TEST_TIMEOUT" -tags integration "${packages[@]}"
}
integration_go() {
  if has_go && [ -n "$(tagged integration)" ]; then check "go: integration tests (race)" go_integration
  else skip go "$(if has_go; then echo "no Go test file starts with //go:build integration"; else echo "$NO_GO"; fi)"; fi
}
site_integration() {
  [ -n "$site_built" ] || site npx astro build >/dev/null 2>&1 || { echo "the site doesn't build: run task build"; return 1; }
  vitest integration "$OUT/integration-site.json"
}
integration_site() {
  if has_site && has_files "$SITE/integration/*.test.ts"; then check "site: integration tests (vitest)" site_integration
  else skip site "$(site_lacks "no integration/*.test.ts in $SITE")"; fi
}

# The behavior, e2e and chaos tests in tests/ run with Playwright against copies of the app. Docker Compose builds the
# copies from compose.yaml and their Dockerfiles, waits until they are healthy, and takes them down afterwards. Each
# test takes a copy and restarts it on empty data (scripts/programs.sh says how), and no test starts a program itself.
# Each kind of test is a Playwright project of tests/playwright.config.ts: behavior is tests/behavior/*.feature, run
# by playwright-bdd; e2e is tests/e2e/*.spec.ts; and chaos is tests/chaos/*.spec.ts.
has_compose() { [ -f compose.yaml ]; }
programs_up() { touch "$RUN/programs.up" && scripts/programs.sh --up; }
programs_down() { [ ! -e "$RUN/programs.up" ] || scripts/programs.sh --down; rm -f "$RUN/programs.up"; }
trap 'programs_down; rm -rf "$RUN"' EXIT

behavior_here() { has_tests && has_files "tests/behavior/*.feature"; }
e2e_here() { has_tests && has_files "tests/e2e/*.spec.ts"; }
chaos_here() { has_tests && has_files "tests/chaos/*.spec.ts"; }
# playwright <kind> [<file>:<line>...] runs the tests of one kind, or only those at the places given, and writes their
# results to .checks/<kind>.json. The behavior tests are made from the .feature files first, and write Cucumber JSON,
# because playwright.config.ts adds that reporter when RESULTS_CUCUMBER names a file. The others write Playwright's
# own JSON report, to the file that PLAYWRIGHT_JSON_OUTPUT_FILE names.
playwright() {
  local kind="$1" results="$PWD/$OUT/$1.json"
  shift
  if [ "$kind" = behavior ]; then
    npx bddgen -c "$PLAYWRIGHT" &&
      RESULTS_CUCUMBER="$results" npx playwright test -c "$PLAYWRIGHT" --project=behavior "$@"
  else
    PLAYWRIGHT_JSON_OUTPUT_FILE="$results" npx playwright test -c "$PLAYWRIGHT" --project="$kind" --reporter=list,json "$@"
  fi
}
# pick <kind> finds the tests of that kind whose own name is NAME, from Playwright's list of the tests, which needs no
# programs running. The behavior tests are made from the .feature files first. It writes the place of each test it
# finds, as <file>:<line>, to $RUN/<kind>.picked, one a line. When the tests can't be listed, because a step has no
# definition or a file doesn't compile, it writes why to $RUN/<kind>.unlisted instead.
pick() {
  local kind="$1" listed="$RUN/$1-list.json" unlisted="$RUN/$1.unlisted"
  : >"$RUN/$kind.picked"
  "${kind}_here" || return 0
  if [ "$kind" = behavior ] && ! npx bddgen -c "$PLAYWRIGHT" >"$unlisted" 2>&1; then return 1; fi
  # When the listing fails, Playwright's error is on stderr, or in its JSON report's errors when it got far enough to
  # write one. A config that doesn't load stops it before it writes any JSON, so then only stderr says why.
  if ! npx playwright test -c "$PLAYWRIGHT" --project="$kind" --list --reporter=json >"$listed" 2>"$unlisted"; then
    [ ! -s "$listed" ] ||
      node -e 'for (const e of require(process.argv[1]).errors ?? []) console.log(e.message);' "$listed" >>"$unlisted" 2>&1
    return 1
  fi
  rm -f "$unlisted"
  # shellcheck disable=SC2016 # the ${...} are JavaScript's template strings, not the shell's
  node -e '
    const report = require(process.argv[1]);
    const places = (suite) => [
      ...(suite.specs ?? []).filter((s) => s.title === process.argv[2]).map((s) => `${s.file}:${s.line}`),
      ...(suite.suites ?? []).flatMap(places),
    ];
    for (const place of (report.suites ?? []).flatMap(places)) console.log(`${report.config.rootDir}/${place}`);
  ' "$listed" "$NAME" >"$RUN/$kind.picked"
}
# named <kind> <what> runs the tests that pick found for NAME. It fails when the tests couldn't be listed, saying why,
# and when none has that name, saying there is no <what> of that name.
named() {
  local kind="$1" what="$2" places
  if [ -f "$RUN/$kind.unlisted" ]; then
    echo "the tests in tests/$kind can't be listed, so none can be found by name:"
    cat "$RUN/$kind.unlisted"
    return 1
  fi
  mapfile -t places <"$RUN/$kind.picked"
  [ "${#places[@]}" -gt 0 ] || { echo "no $what in tests/$kind is named \"$NAME\""; return 1; }
  playwright "$kind" "${places[@]}"
}
# tests_step <kind> <label> <what> runs a behavior, e2e or chaos step: every test of that kind, or, when NAME is set,
# only the test with that name.
tests_step() {
  local kind="$1" label="$2" what="$3"
  if [ -n "$NAME" ]; then check "$label: the $what \"$NAME\"" named "$kind" "$what"
  elif "${kind}_here"; then check "$label" playwright "$kind"
  else skip "$label" "no tests/$kind/$(if [ "$kind" = behavior ]; then echo '*.feature'; else echo '*.spec.ts'; fi)"; fi
}
step_behavior() { tests_step behavior "tests: behavior (playwright-bdd)" scenario; }
step_e2e() { tests_step e2e "tests: e2e (playwright)" journey; }
step_chaos() { tests_step chaos "tests: chaos (playwright)" "chaos test"; }
# wanted <kind> succeeds when the step has tests to run on the app's copies: when NAME is set, a test with that name,
# and otherwise any test.
wanted() { if [ -n "$NAME" ]; then [ -s "$RUN/$1.picked" ]; else "${1}_here"; fi; }
# tests <step>... runs the behavior, e2e and chaos steps that were asked for, one after the other, on the app's
# copies. The copies come up first when a step has tests to run on them, and go down afterwards.
tests() {
  local s up=1 need=""
  for s in "$@"; do
    [ -z "$NAME" ] || pick "$s"
    ! wanted "$s" || need=1
  done
  if has_compose && [ -n "$need" ]; then
    part=programs step="$1"
    check "compose: programs up" programs_up >"$RUN/programs.log" 2>&1 || up=""
  fi
  for s in "$@"; do
    part="$s" step="$s"
    if [ -n "$up" ] || ! wanted "$s"; then "step_$s"; else skip tests "the programs did not come up"; fi >"$RUN/$s.log" 2>&1
  done
  programs_down
}

# Coverage measures what the unit tests run, so when the coverage step runs alone, it runs the unit tests first. Each
# side writes its percent to $RUN/coverage-<side> for coverage.json, or null when it has nothing to measure.
coverage_go() {
  if has_go; then check "go: coverage ≥ ${COVERAGE_MIN}%" go_coverage; else echo null >"$RUN/coverage-go" && skip go "$NO_GO"; fi
}
go_coverage() {
  [ -n "$unit_ran" ] || go_unit >/dev/null 2>&1 || { echo "the unit tests fail: run task unit"; return 1; }
  local counted="$OUT/go-cover.counted" total
  grep -vE "$COVERAGE_EXCLUDE" "$OUT/go.out" >"$counted"
  [ "$(wc -l <"$counted")" -gt 1 ] || { echo null >"$RUN/coverage-go" && note "no Go statements to count"; return 0; }
  total="$(go tool cover -func="$counted" | awk '/^total:/ { sub("%", "", $3); print $3 }')"
  echo "$total" >"$RUN/coverage-go"
  note "Go coverage ${total}% (needs ${COVERAGE_MIN}%)"
  awk -v t="$total" -v m="$COVERAGE_MIN" 'BEGIN { exit !(t >= m) }' && return 0
  echo "Go coverage ${total}% is below ${COVERAGE_MIN}%. The least-covered functions:"
  go tool cover -func="$counted" | grep -v '^total:' | sort -k3 -n | head -10
  return 1
}
coverage_site() {
  if site_unit_tests; then check "site: coverage ≥ ${COVERAGE_MIN}%" site_coverage
  else echo null >"$RUN/coverage-site" && skip site "$(site_lacks "no *.test.ts in $SITE/src")"; fi
}
site_coverage() {
  [ -n "$unit_ran" ] || site_unit >/dev/null 2>&1 || { echo "the unit tests fail: run task unit"; return 1; }
  # shellcheck disable=SC2016 # the ${...} are JavaScript's template strings, not the shell's
  node -e '
    const { total: t, ...files } = require(process.argv[1]), min = Number(process.argv[2]);
    require("node:fs").writeFileSync(process.argv[3], `${t.lines.pct}\n`);
    const low = ["lines", "statements", "functions", "branches"].filter((k) => t[k].pct < min);
    console.log(`site coverage: lines ${t.lines.pct}%, branches ${t.branches.pct}% (needs ${min}% each)`);
    if (!low.length) process.exit(0);
    console.log(`below ${min}%: ${low.join(", ")}. The files below it:`);
    for (const [file, c] of Object.entries(files)) {
      const under = low.filter((k) => c[k].pct < min).map((k) => `${k} ${c[k].pct}%`);
      if (under.length) console.log(`  ${file.replace(process.argv[4], "")}: ${under.join(", ")}`);
    }
    process.exit(1);
  ' "$PWD/$OUT/site-coverage/coverage-summary.json" "$COVERAGE_MIN" "$RUN/coverage-site" "$PWD/"
}
# coverage_json writes .checks/coverage.json from both sides' percents, once both are known.
coverage_json() {
  [ -f "$RUN/coverage-go" ] && [ -f "$RUN/coverage-site" ] || return 0
  printf '{"go": %s, "site": %s}\n' "$(cat "$RUN/coverage-go")" "$(cat "$RUN/coverage-site")" >"$OUT/coverage.json"
}

# results <step> prints the files in .checks/ that the step writes, which are deleted before it runs. The coverage
# step runs the unit tests when it runs alone, and the unit step makes what coverage.json is measured from, so each of
# the two deletes the other's files too.
results() {
  case "$1" in
    unit | coverage) echo unit-go.json unit-site.json go.out go-cover.counted site-coverage coverage.json ;;
    integration) echo integration-go.json integration-site.json ;;
    behavior | e2e | chaos) echo "$1.json" ;;
  esac
}

# parts <step> prints the step's parts in the order they are printed. A part is what one job runs and logs.
parts() {
  case "$1" in
    lint) echo lint_go lint_site lint_tests lint_docs ;;
    behavior | e2e | chaos) echo programs "$1" ;;
    *) echo "$1_go $1_site" ;;
  esac
}
asked() { case " $ASKED " in *" ${1%_*} "*) return 0 ;; esac; return 1; }
# job <part>... runs the parts that were asked for in the background, one after the other, each logging to
# $RUN/<part>.log.
job() {
  local p todo=""
  for p in "$@"; do ! asked "$p" || todo="$todo $p"; done
  [ -n "$todo" ] || return 0
  (for part in $todo; do step="${part%_*}" && "$part" >"$RUN/$part.log" 2>&1; done) &
  for p in $todo; do printf -v "pid_$p" %s "$!"; done
}

usage="usage: scripts/checks.sh <step>... [--name <name>] (steps: $STEPS)"
NAME="" asked_steps=()
while [ "$#" -gt 0 ]; do
  case "$1" in
    --name) [ "$#" -ge 2 ] && [ -n "$2" ] || { echo "--name needs a name. $usage"; exit 2; }; NAME="$2" && shift 2 ;;
    *) asked_steps+=("$1") && shift ;;
  esac
done
set -- "${asked_steps[@]}"
[ "$#" -gt 0 ] || { echo "$usage"; exit 2; }
for step in "$@"; do case " $STEPS " in *" $step "*) ;; *) echo "unknown step: $step (steps: $STEPS)"; exit 2 ;; esac; done
for step in "$@"; do
  case "$step" in behavior | e2e | chaos) ;; *) [ -z "$NAME" ] || { echo "--name is for behavior, e2e and chaos, not $step"; exit 2; } ;; esac
done
ASKED="$*"
mkdir -p "$OUT"
for step in "$@"; do for file in $(results "$step"); do rm -rf "${OUT:?}/$file"; done; done
echo "🚀 Checks: $*${NAME:+ named \"$NAME\"} | coverage min ${COVERAGE_MIN}% | up to ${COPIES} copies of the programs"
job lint_go lint_docs
job build_go
job unit_go coverage_go
job integration_go
job lint_site build_site integration_site
job unit_site coverage_site
job lint_tests
asked_tests=""
for step in "$@"; do case "$step" in behavior | e2e | chaos) case " $asked_tests " in *" $step "*) ;; *) asked_tests="$asked_tests $step" ;; esac ;; esac; done
if [ -n "$asked_tests" ]; then
  # shellcheck disable=SC2086 # each step is one word, so splitting the list is what's wanted
  tests $asked_tests >/dev/null 2>&1 &
  for step in $asked_tests programs; do printf -v "pid_$step" %s "$!"; done
fi

for step in "$@"; do
  echo && echo "▶ $step"
  for part in $(parts "$step"); do
    pid="pid_$part" && pid="${!pid:-}"
    [ -z "$pid" ] || wait "$pid" 2>/dev/null
    # A part's log is deleted once printed, so a part two steps share is printed once.
    [ ! -f "$RUN/$part.log" ] || { cat "$RUN/$part.log" && rm "$RUN/$part.log"; }
  done
done
! asked coverage || coverage_json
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
