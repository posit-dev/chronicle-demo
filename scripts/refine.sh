#!/bin/sh
# Forces the Chronicle server to aggregate and curate one day's data now. On
# its own, the server does this about 30 hours after the day starts (UTC).
#
#   refine.sh                 today (UTC), including the current hour
#   refine.sh YYYY-MM-DD      a given day
#
# With -d, restructure compacts only the hours before 01:00 of that day, so for
# today the script leaves -d out and the server uses the current time.
set -eu

repo_root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
. "$repo_root/scripts/lib.sh"

if [ $# -gt 0 ]; then
  compose exec -T chronicle-server /usr/bin/chronicle restructure \
    -c /etc/posit-chronicle/posit-chronicle.gcfg -d "$1"
else
  compose exec -T chronicle-server /usr/bin/chronicle restructure \
    -c /etc/posit-chronicle/posit-chronicle.gcfg
fi
