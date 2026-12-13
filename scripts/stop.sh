#!/bin/sh
# Stops both setups and removes their containers and volumes. Safe to run when
# nothing is running.
set -eu

repo_root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
. "$repo_root/scripts/lib.sh"

COMPOSE_FILE=$(all_compose_files)
if [ -z "$COMPOSE_FILE" ]; then
  exit 0
fi
compose down -v --remove-orphans
