#!/bin/sh
# Runs docker compose for the main setup with the project name and settings the
# other scripts use, for example:
#   sh scripts/compose.sh restart workbench-a
#   sh scripts/compose.sh logs chronicle-server
set -eu

repo_root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
. "$repo_root/scripts/lib.sh"

compose "$@"
