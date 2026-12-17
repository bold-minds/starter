#!/usr/bin/env bash
# programs.sh <command>...: ready COPIES copies of the app's programs with Docker Compose (built from their Dockerfiles,
# copy 0 started and waited on until healthy), run the command from the repo's root against them, take them down, and
# exit with the command's code. One test run alone, for example:
#   scripts/programs.sh sh -c "cd server && go test -tags behavior -count=1 -run 'TestFeatures/^Adding_a_thing$' -v ./features"
#   scripts/programs.sh sh -c 'cd site && npx bddgen -c tests/playwright.config.ts &&
#     npx playwright test -c tests/playwright.config.ts --project behavior --grep "home counts"'
# programs.sh --up and programs.sh --down do each half alone (scripts/checks.sh uses them around `task behavior`/`e2e`).
#
# Copy <n> (0 to COPIES-1) is the Compose project "$COMPOSE_PROJECT_NAME-<n>": every service of compose.yaml, on its own
# network, its ports published on free ports of 127.0.0.1. One test runs on a copy at a time, so COPIES tests run side
# by side: a test worker takes a copy, restarts it on empty data (`docker compose -p <copy> restart --timeout 1`, then
# `docker compose -p <copy> up --wait --no-build --no-recreate`, which starts a copy not running yet, from copy 0's
# images) and asks where it listens (`docker compose -p <copy> port <service> <port>`; a restart publishes it on a new
# port). A run starts no more copies than it uses. COPIES is 1 unless set.
set -u
cd "$(dirname "$0")/.." || exit 2
# The project name as checks.sh sets it: a folder name like "app_" would give an image name Docker refuses.
export COMPOSE_PROJECT_NAME="${COMPOSE_PROJECT_NAME:-$(basename "$PWD" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9' '-' | sed 's/^-*//; s/-*$//')}"
export COPIES="${COPIES:-1}"
first="$COMPOSE_PROJECT_NAME-0"

# up: build the images and start copy 0, then give each other copy copy 0's built images, under its own names.
up() {
  local image i
  docker compose -p "$first" up --build --wait --quiet-pull --detach || return 1
  for image in $(docker compose -p "$first" config --images); do
    case "$image" in "$first"-*) ;; *) continue ;; esac
    for ((i = 1; i < COPIES; i++)); do docker tag "$image" "$COMPOSE_PROJECT_NAME-$i-${image#"$first"-}" || return 1; done
  done
}
# down: every copy taken down, side by side.
down() {
  local i
  for ((i = 0; i < COPIES; i++)); do
    docker compose -p "$COMPOSE_PROJECT_NAME-$i" down --volumes --remove-orphans >/dev/null 2>&1 &
  done
  wait
}

case "${1:-}" in
  --up) up ;;
  --down) down ;;
  "") echo "usage: scripts/programs.sh <command>... | --up | --down"; exit 2 ;;
  *)
    trap down EXIT
    up || exit 1
    "$@"
    ;;
esac
