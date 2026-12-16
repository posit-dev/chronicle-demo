#!/bin/sh
# Prints the Chronicle server's status: its storage and the hosts sending to it.
# Without a separate server (start.sh --no-server), it prints the status of the
# server in each product. Exits non-zero if a server isn't running or the status
# command fails.
set -eu

repo_root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
. "$repo_root/scripts/lib.sh"

for service in $(chronicle_servers); do
  echo "==> $service"
  chronicle_cli "$service" status
done
