#!/usr/bin/env bash
# Checks that the checks catch what they are for, by planting faults in a copy of the app (`task faults`). It isn't
# part of `task validate`, because it runs validate's steps several times over; CI runs it as a job of its own when
# the checks change (.github/workflows/faults.yml).
#
# It copies the app as it stands, the files git tracks and new ones it doesn't ignore, to a temporary folder and runs
# `task setup` there. Into that copy it plants a behavior scenario and a journey that pass, and checks that every step
# of `task validate` is green, that each step left its result files in .checks/, that `task behavior NAME=...` runs a
# scenario by its name and fails for a name no scenario has, that git and the program's image build leave out the
# folder each program keeps its data in when it isn't given -data, and that `task run` stops the app and fails when a
# program can't start, and stops it and exits 0 on Ctrl-C. Then it plants one fault at a time, runs the one step that
# should catch it, and checks that the step fails at the right check and for the right reason, which the check's
# output has to mention:
#   a lint error in Go, in the site                 lint: golangci-lint (unused), eslint (no-var)
#   a type error in Go, in the site, in tests/      build: go build, astro check; lint: tsc (the compiler's message)
#   a function newer than Node 22, site and tests/  build: astro check; lint: tsc (the compiler's message)
#   a failing unit test in Go, in the site          unit (the failure's message)
#   a failing behavior scenario                     behavior (what it expected), and behavior.json says it failed
#   a failing journey                               e2e (what it expected), and e2e.json says it failed
#   a journey left focused with `.only`             e2e (Playwright's forbidOnly)
#   code no test runs, in Go and in the site        coverage (the file with that code)
# Each fault is taken out again before the next one goes in. It exits 1 when a check stays green on its fault or
# fails for another reason, or when the copy isn't green to begin with. It needs what `task validate` needs: Go,
# Node, Task and Docker with Compose v2; and `timeout`, which Linux has (on macOS, from Homebrew's coreutils, with its
# gnubin folder on the PATH).
set -u
cd "$(dirname "$0")/.." || exit 2
tmp="$(mktemp -d)"
copy="$tmp/$(basename "$PWD")-faults" # its Compose project is named after this folder, apart from the app's own
trap 'rm -rf "$tmp"' EXIT
failed=0

# put <path> writes what it reads from stdin to the copy's file at <path>.
put() { mkdir -p "$copy/$(dirname "$1")" && cat >"$copy/$1"; }
# checks <step>... [--name <name>] runs the copy's scripts/checks.sh and keeps its output in $tmp/checks.log.
checks() { (cd "$copy" && scripts/checks.sh "$@") >"$tmp/checks.log" 2>&1; }
pass() { echo "  ✅ $1"; }
fail() { echo "  ❌ $1" && sed 's/^/       /' "$tmp/checks.log" && failed=1; }

echo "🧪 Faults, in a copy of the app at $copy"
mkdir -p "$copy"
git ls-files -co --exclude-standard -z | while IFS= read -r -d '' file; do [ ! -e "$file" ] || printf '%s\0' "$file"; done |
  tar --null -T - -cf - | tar -xf - -C "$copy"
(cd "$copy" && git init -q && task setup) >"$tmp/checks.log" 2>&1 || { fail "task setup in the copy" && exit 1; }

# plant_tests plants a scenario and a journey that pass: the server says it is up, and the site's first page opens
# while it is. Given a word the server should say to the scenario or to the journey, it plants one that fails instead.
# Neither looks at what the page shows, which is the app's own and changes when its first screen comes.
SCENARIO="The server says it is up"
JOURNEY="A visitor opens the site while the server is up"
plant_tests() {
  put tests/behavior/planted.feature <<EOF
Feature: Planted

  Scenario: $SCENARIO
    Then the server says "${1:-ok}"
EOF
  put tests/behavior/steps/planted.ts <<'EOF'
import { expect, Then } from "../../programs.ts";

Then("the server says {string}", async ({ api }, want: string) => {
  const res = await api.get("/health");
  expect(await res.text()).toBe(want);
});
EOF
  put tests/e2e/planted.spec.ts <<EOF
import { expect, test } from "../programs.ts";

test("$JOURNEY", async ({ page, api }) => {
  const opened = await page.goto("/");
  expect(opened?.ok()).toBe(true);
  expect(await (await api.get("/health")).text()).toBe("${2:-ok}");
});
EOF
  (cd "$copy" && npx prettier --write tests >/dev/null)
}
plant_tests

if checks lint build unit integration behavior e2e chaos coverage; then
  pass "the copy, with a scenario and a journey planted, passes every step of task validate"
else fail "the copy, with a scenario and a journey planted, fails task validate"; fi
missing=""
for file in unit-go.json unit-site.json integration-go.json integration-site.json behavior.json e2e.json coverage.json; do
  [ -s "$copy/.checks/$file" ] || missing="$missing $file"
done
if [ -z "$missing" ] && grep -qE '^\{"go": [0-9.]+, "site": [0-9.]+\}$' "$copy/.checks/coverage.json"; then
  pass "each step left its results in .checks/"
else
  echo "missing or empty:${missing:- none}; coverage.json: $(cat "$copy/.checks/coverage.json" 2>/dev/null)" >"$tmp/checks.log"
  fail "each step left its results in .checks/"
fi
if checks behavior --name "$SCENARIO"; then pass "task behavior NAME=\"$SCENARIO\" passes"
else fail "task behavior NAME=\"$SCENARIO\" fails"; fi
if checks behavior --name "No scenario has this name"; then fail "task behavior NAME=<a name no scenario has> passes"
elif grep -q 'no scenario in tests/behavior is named "No scenario has this name"' "$tmp/checks.log"; then
  pass "task behavior NAME=<a name no scenario has> fails, saying so"
else fail "task behavior NAME=<a name no scenario has> fails, but not for that"; fi

# Each program, started from the root with no -data, makes its data folder there, then stops at the address it can't
# use. That folder will hold people's data, so a file in it has to be one git ignores, and one the program's image
# build leaves out: its Dockerfile's `build` stage, which copies the repo into its working folder, mustn't have it.
# kept_out <program> <folder>... succeeds when that stage has none of the files planted in the folders.
kept_out() {
  local image folder in=0
  image="$(cd "$copy" && docker build -q --target build -f "$1/Dockerfile" .)" || return 1
  shift
  for folder in "$@"; do
    docker run --rm --entrypoint sh "$image" -c "test ! -e '$folder/planted'" ||
      { echo "the image has $folder/planted" && in=1; }
  done
  docker image rm "$image" >/dev/null
  return "$in"
}
for main in "$copy"/cmd/*/main.go; do
  program="${main%/main.go}" && program="${program#"$copy"/}"
  before="$(ls -A "$copy")"
  (cd "$copy" && go run "./$program" -addr nowhere) >"$tmp/checks.log" 2>&1
  made="$(comm -13 <(echo "$before") <(ls -A "$copy"))"
  if [ -z "$made" ]; then fail "$program, started with no -data, makes a data folder in the root"; continue; fi
  for folder in $made; do touch "$copy/$folder/planted"; done
  # shellcheck disable=SC2086 # each folder is one word, as ls printed it
  shown="$(cd "$copy" && git ls-files -o --exclude-standard -- $made)"
  if [ -z "$shown" ]; then pass "git ignores the data $program keeps by default, in $made/"
  else echo "git shows: $shown" >"$tmp/checks.log" && fail "git ignores the data $program keeps by default"; fi
  # shellcheck disable=SC2086 # each folder is one word, as ls printed it
  if kept_out "$program" $made >"$tmp/checks.log" 2>&1; then pass "$program's image leaves out its data, in $made/"
  else fail "$program's image leaves out its data"; fi
  for folder in $made; do rm -rf "${copy:?}/$folder"; done
done

# run_app <first port> starts `task run` in the copy in the background, with its output in $tmp/checks.log, and sets
# run to its process. `timeout` stops it, and all it started, after two minutes: Task waits on its command when told to
# stop, so a run that hangs would hang this script too. `timeout` leads a process group of its own, as a shell makes
# one for what it runs in a terminal, so Ctrl-C is a SIGINT to that group.
run_app() {
  (cd "$copy" && exec timeout -k 10 120 task run RUN_PORT="$1") >"$tmp/checks.log" 2>&1 &
  run=$!
}
# ended waits for the run to end and sets code to its exit code, and left to what it left running from the copy, which
# it then stops.
ended() {
  wait "$run"
  code=$?
  left="$(pgrep -fl "$copy/")" && pkill -f "$copy/"
}

# `task run` stops the whole app and fails when a part of it stops by itself: here the first program, given a port
# that can't be one, 99999.
run_app 99999
ended
if [ "$code" -ne 0 ] && grep -q "so the rest are stopping too" "$tmp/checks.log" && [ -z "$left" ]; then
  pass "task run stops the rest of the app and fails when a program can't start"
else
  echo "exit code $code; still running: ${left:-nothing}" >>"$tmp/checks.log"
  fail "task run stops the rest of the app and fails when a program can't start"
fi

# Ctrl-C on `task run`, once every program listens and the site is ready, stops the whole app, cleanly: it exits 0.
# The first program takes a port free now, from the system.
programs="$(compgen -G "$copy/cmd/*/main.go" | wc -l)"
up() {
  [ "$(grep -c "msg=listening" "$tmp/checks.log")" -ge "$programs" ] &&
    { ! compgen -G "$copy/*/astro.config.mjs" >/dev/null || grep -q "ready in" "$tmp/checks.log"; }
}
run_app "$(node -e 'const s = require("node:net").createServer().listen(0, "127.0.0.1", () => {
  console.log(s.address().port);
  s.close();
});')"
until up || ! kill -0 "$run" 2>/dev/null; do sleep 1; done
# A terminal's Ctrl-C reaches each process of the group once. `timeout`, which no terminal has, would pass it on
# again, and Task gives up waiting at the third, so it is left out.
for process in $(pgrep -g "$run"); do [ "$process" = "$run" ] || kill -INT "$process" 2>/dev/null; done
ended
if [ "$code" -eq 0 ] && [ -z "$left" ]; then pass "Ctrl-C on task run stops the app and exits 0"
else
  echo "exit code $code; still running: ${left:-nothing}" >>"$tmp/checks.log"
  fail "Ctrl-C on task run stops the app and exits 0"
fi

# printed <check> prints what the failed check <check> printed in $tmp/checks.log: the lines below its ❌ line, up to
# the next check.
printed() { awk -v check="❌ $1" 'index($0, check) { on = 1; next } on && /^  (✅|❌|⏭️)/ { on = 0 } on' "$tmp/checks.log"; }
# caught <fault> <step> <check> <reason> runs the step on the copy with the fault planted. It checks that the step
# fails at <check>, and that what the check printed includes <reason>, such as the rule's name or the compiler's
# message. That way a fault can't pass for caught when another rule fails in its place. Then the fault comes out, and
# the copy is as it was, with only the passing scenario and journey planted.
caught() {
  if checks "$2"; then fail "$1: task $2 passes"
  elif ! grep -qF "❌ $3" "$tmp/checks.log"; then fail "$1: task $2 fails, but not at \"$3\""
  elif printed "$3" | grep -qF -- "$4"; then pass "$1: task $2 fails at \"$3\", saying \"$4\""
  else fail "$1: task $2 fails at \"$3\", but not saying \"$4\""; fi
  rm -rf "$copy/internal/planted" "$copy/site/src/planted.ts" "$copy/site/src/planted.test.ts" "$copy/tests/planted.ts" \
    "$copy/tests/e2e/focused.spec.ts"
  plant_tests
}
# result <file> <name> prints "passed" or "failed": what .checks/<file> says about the test with that name. In
# Cucumber JSON a scenario failed when one of its steps did; in Playwright's JSON report each test says whether it
# passed.
result() {
  node -e '
    const report = require(process.argv[1]), name = process.argv[2];
    if (Array.isArray(report)) {
      const steps = report.flatMap((f) => f.elements).filter((s) => s.name === name).flatMap((s) => s.steps);
      console.log(steps.some((s) => s.result.status === "failed") ? "failed" : "passed");
    } else {
      const specs = (s) => [...(s.specs ?? []), ...(s.suites ?? []).flatMap(specs)];
      console.log(report.suites.flatMap(specs).filter((s) => s.title === name).every((s) => s.ok) ? "passed" : "failed");
    }
  ' "$copy/.checks/$1" "$2" 2>/dev/null
}

put internal/planted/planted.go <<'EOF'
// Package planted holds a fault planted by scripts/faults.sh: a function nothing calls.
package planted

func unused() {}
EOF
caught "a lint error in Go" lint "go: golangci-lint" "func unused is unused (unused)"

put site/src/planted.ts <<'EOF'
// A fault planted by scripts/faults.sh: `var` where the lint wants `const`.
export var planted = 1;
EOF
caught "a lint error in the site" lint "site: eslint" "no-var"

put internal/planted/planted.go <<'EOF'
// Package planted holds a fault planted by scripts/faults.sh: a string where an int goes.
package planted

// Planted is the fault.
var Planted int = "a string"
EOF
caught "a type error in Go" build "go: build" 'cannot use "a string"'

put site/src/planted.ts <<'EOF'
// A fault planted by scripts/faults.sh: a string where a number goes.
export const planted: number = "a string";
EOF
caught "a type error in the site" build "site: astro check" "Type 'string' is not assignable to type 'number'"

put tests/planted.ts <<'EOF'
// A fault planted by scripts/faults.sh: a string where a number goes.
export const planted: number = "a string";
EOF
caught "a type error in tests/" lint "tests: tsc" "Type 'string' is not assignable to type 'number'"

# newer_node prints a file that calls randomUUIDv7, which came in Node 26. Node's types are those of the Node the app
# runs on, 22, so the type check refuses it.
newer_node() {
  cat <<'EOF'
// A fault planted by scripts/faults.sh: a function Node 22 doesn't have.
import { randomUUIDv7 } from "node:crypto";

export const planted: string = randomUUIDv7();
EOF
}
newer_node | put site/src/planted.ts
caught "a function newer than Node 22, in the site" build "site: astro check" "no exported member named 'randomUUIDv7'"
newer_node | put tests/planted.ts
caught "a function newer than Node 22, in tests/" lint "tests: tsc" "no exported member named 'randomUUIDv7'"

put internal/planted/planted.go <<'EOF'
// Package planted holds a fault planted by scripts/faults.sh.
package planted
EOF
put internal/planted/planted_test.go <<'EOF'
package planted_test

import "testing"

func Test_Planted_Succeeds(t *testing.T) {
	t.Parallel()
	t.Fatal("a failure planted by scripts/faults.sh")
}
EOF
caught "a failing unit test in Go" unit "go: unit tests (race)" "a failure planted by scripts/faults.sh"

put site/src/planted.test.ts <<'EOF'
import { expect, test } from "vitest";

test("a failure planted by scripts/faults.sh", () => {
  expect(1).toBe(2);
});
EOF
caught "a failing unit test in the site" unit "site: unit tests (vitest)" "expected 1 to be 2"

plant_tests "a planted fault"
caught "a failing behavior scenario" behavior "tests: behavior (playwright-bdd)" 'Expected: "a planted fault"'
if [ "$(result behavior.json "$SCENARIO")" = failed ]; then pass "behavior.json says \"$SCENARIO\" failed"
else echo "it says: $(result behavior.json "$SCENARIO")" >"$tmp/checks.log" && fail "behavior.json says \"$SCENARIO\" failed"; fi

plant_tests ok "a planted fault"
caught "a failing journey" e2e "tests: e2e (playwright)" 'Expected: "a planted fault"'
if [ "$(result e2e.json "$JOURNEY")" = failed ]; then pass "e2e.json says \"$JOURNEY\" failed"
else echo "it says: $(result e2e.json "$JOURNEY")" >"$tmp/checks.log" && fail "e2e.json says \"$JOURNEY\" failed"; fi

# A journey left focused, which would run alone and skip the planted one, that fails.
plant_tests ok "a planted fault"
put tests/e2e/focused.spec.ts <<'EOF'
import { test } from "../programs.ts";

test.only("a journey left focused by mistake", () => {});
EOF
caught "a journey left focused with .only" e2e "tests: e2e (playwright)" "item focused with '.only' is not allowed"

put internal/planted/planted.go <<'EOF'
// Package planted holds a fault planted by scripts/faults.sh: code no test runs.
package planted

// Sum adds the numbers from 1 to n, the long way.
func Sum(n int) int {
	total := 0
	for i := 1; i <= n; i++ {
		switch {
		case i%15 == 0:
			total += i
		case i%5 == 0:
			total += i
		case i%3 == 0:
			total += i
		default:
			total += i
		}
	}
	return total
}
EOF
caught "code no test runs, in Go" coverage "go: coverage" "internal/planted/planted.go"

put site/src/planted.ts <<'EOF'
// A fault planted by scripts/faults.sh: code no test runs.
export const sum = (n: number): number => {
  let total = 0;
  for (let i = 1; i <= n; i += 1) {
    if (i % 15 === 0) {
      total += i;
    } else if (i % 5 === 0) {
      total += i;
    } else if (i % 3 === 0) {
      total += i;
    } else {
      total += i;
    }
  }
  return total;
};

export const product = (n: number): number => {
  let total = 1;
  for (let i = 1; i <= n; i += 1) {
    if (i % 2 === 0) {
      total *= i;
    } else {
      total *= i;
    }
  }
  return total;
};
EOF
caught "code no test runs, in the site" coverage "site: coverage" "site/src/planted.ts"

echo
if [ "$failed" -eq 0 ]; then echo "🎉 Every fault turned its step red."; else echo "💥 A check missed its fault (above)."; exit 1; fi
