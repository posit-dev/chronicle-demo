#!/bin/sh
# Checks the legacy V1 Chronicle server.
#
#   check-v1.sh
#     Passes when the V1 server's status lists the Connect, Workbench A and
#     Workbench B agents and it has stored data.
#
#   check-v1.sh --host <service>
#     Passes when the V1 server received data from that host in the last
#     3 minutes.
set -eu

repo_root=$(CDPATH='' cd -- "$(dirname -- "$0")/../.." && pwd)
COMPOSE_FILE=$repo_root/compose.yaml:$repo_root/legacy-v1/compose.yaml
export COMPOSE_FILE
# shellcheck source=scripts/lib.sh
. "$repo_root/scripts/lib.sh"

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

status=$(compose exec -T chronicle-v1-server /chronicle status) ||
  fail "the V1 server isn't running"
printf '%s\n' "$status" | sed -n '/Agents Reporting/,/Storage Locations/p'

# Prints the seconds since 1970 for a UTC time like 2026-12-14T00:45:49Z, with
# either GNU or BSD date.
epoch() {
  date -u -d "$1" +%s 2>/dev/null || date -j -u -f '%Y-%m-%dT%H:%M:%SZ' "$1" +%s
}

if [ "${1:-}" = "--host" ]; then
  host=${2:?usage: check-v1.sh [--host <service>]}
  # The newest "Last Received" time among the host's lines in the status.
  last=$(printf '%s\n' "$status" | awk -v h="$host" '$1 == h { print $NF }' | sort | tail -n 1)
  [ -n "$last" ] || fail "the V1 server has never received data from $host"
  age=$(($(date -u +%s) - $(epoch "$last")))
  [ "$age" -le 180 ] || fail "the V1 server last received data from $host $age seconds ago"
  echo "PASS: the V1 server received data from $host $age seconds ago"
  exit 0
fi

for host in connect workbench-a workbench-b; do
  printf '%s\n' "$status" | grep -q "^ *$host " || fail "the V1 server lists no agent on $host"
done
files=$(compose exec -T chronicle-v1-server find /var/lib/posit-chronicle/data -type f | wc -l)
[ "$files" -gt 0 ] || fail "the V1 server has stored no data"
echo "PASS"
