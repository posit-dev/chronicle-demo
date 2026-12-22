#!/bin/sh
# Forces the Chronicle server to aggregate and curate one day's data now. On
# its own, the server does this about 30 hours after the day starts (UTC).
# Without a separate server (start.sh --no-server), it runs in every product,
# because each server compacts only its own data. The last run, in Connect,
# aggregates the data of all of them.
#
#   refine.sh                 today (UTC), including the current hour
#   refine.sh YYYY-MM-DD      a given day
#
# With -d, restructure compacts only the hours before 01:00 of that day, so for
# today the script leaves -d out and the server uses the current time.
#
# restructure can report errors and still exit with status zero, so the script
# also checks its output. It runs in every server before it fails.
set -eu

repo_root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
. "$repo_root/scripts/lib.sh"

failed=''
for service in $(chronicle_servers); do
  echo "==> $service"
  status=0
  if [ $# -gt 0 ]; then
    output=$(chronicle_cli "$service" restructure -d "$1") || status=$?
  else
    output=$(chronicle_cli "$service" restructure) || status=$?
  fi
  printf '%s\n' "$output"
  if [ "$status" -ne 0 ] || printf '%s\n' "$output" | grep -q '^Errors:'; then
    failed="$failed $service"
  fi
done

if [ -n "$failed" ]; then
  echo "FAIL: errors while refining the data in:$failed" >&2
  echo "      If the error says the lock is held, wait a few minutes and run this again." >&2
  exit 1
fi
