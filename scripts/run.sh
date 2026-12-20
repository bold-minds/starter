#!/usr/bin/env bash
# `task run`: the app, run directly for a quick edit-and-look loop (Compose is for the tests).
#   scripts/run.sh [<first port>]
# Each Go program, cmd/<program>/, answers on 127.0.0.1 from <first port> (8080 unless given) up and keeps its data in
# .data/<program>/, and the site answers on 4321. Ctrl-C stops them all. When one of them stops by itself, such as a
# program that can't have its port, the rest are stopped too and it fails, so the app never runs by halves.
# `--ignore-lock` keeps Astro's dev server in the foreground, where it is stopped with the rest, also when an AI agent
# runs it: Astro puts it in the background for one otherwise.
set -u
cd "$(dirname "$0")/.." || exit 2
port="${1:-8080}" parts=()

# stop <pid> stops a process and every process under it: `go run` and npx leave what they started running when they
# are stopped alone.
stop() {
  local child
  for child in $(pgrep -P "$1"); do stop "$child"; done
  kill "$1" 2>/dev/null
}
# stop_all stops every part, and waits until they have all stopped. A second Ctrl-C meanwhile would end the wait and
# leave a part running, so it is ignored.
stop_all() {
  local part
  trap '' INT TERM
  for part in "${parts[@]}"; do stop "$part"; done
  wait
}
trap stop_all EXIT
# Ctrl-C, or a SIGTERM, is a stop the person asked for: a clean one.
trap 'exit 0' INT TERM

for main in cmd/*/main.go; do
  [ -f "$main" ] || continue
  program="${main%/main.go}" && program="${program#cmd/}"
  echo "$program: http://127.0.0.1:$port"
  go run "./cmd/$program" -addr "127.0.0.1:$port" -data ".data/$program" &
  parts+=("$!") port=$((port + 1))
done
for config in */astro.config.mjs; do
  [ -f "$config" ] || continue
  (cd "${config%/*}" && npx astro dev --ignore-lock) &
  parts+=("$!")
done
[ "${#parts[@]}" -gt 0 ] || exit 0

wait -n
echo "run: a part of the app stopped by itself (exit $?), so the rest are stopping too" >&2
exit 1
