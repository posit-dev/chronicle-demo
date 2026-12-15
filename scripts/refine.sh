#!/bin/sh
# Forces the Chronicle server to aggregate and curate one day's data now. On
# its own, the server does this about 30 hours after the day starts (UTC).
# Without a separate server (start.sh --no-server), it runs in every product,
# because each server compacts only its own data, and Connect's run, the last,
# aggregates the data of all of them.
#
#   refine.sh                 today (UTC), including the current hour
#   refine.sh YYYY-MM-DD      a given day
#
# With -d, restructure compacts only the hours before 01:00 of that day, so for
# today the script leaves -d out and the server uses the current time.
set -eu

repo_root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
. "$repo_root/scripts/lib.sh"

for service in $(chronicle_servers); do
  echo "==> $service"
  if [ $# -gt 0 ]; then
    chronicle_cli "$service" restructure -d "$1"
  else
    chronicle_cli "$service" restructure
  fi
done
