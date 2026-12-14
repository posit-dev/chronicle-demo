#!/bin/sh
# Forces the Chronicle server to aggregate and curate one day's data now. On
# its own, the server does this about 30 hours after the day starts (UTC).
#
#   refine.sh [YYYY-MM-DD]    defaults to today (UTC)
set -eu

repo_root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
. "$repo_root/scripts/lib.sh"

day=${1:-$(date -u +%Y-%m-%d)}
compose exec -T chronicle-server /usr/bin/chronicle restructure \
  -c /etc/posit-chronicle/posit-chronicle.gcfg -d "$day"
