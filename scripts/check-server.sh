#!/bin/sh
# Prints the Chronicle server's status: its storage and the hosts sending to it.
# Exits non-zero if the server isn't running or the status command fails.
set -eu

repo_root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
. "$repo_root/scripts/lib.sh"

compose exec -T chronicle-server /usr/bin/chronicle status -c /etc/posit-chronicle/posit-chronicle.gcfg
