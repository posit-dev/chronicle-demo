#!/bin/sh
# Stops both setups and removes their containers and volumes, except the usage
# report's R package library. Safe to run when nothing is running.
set -eu

repo_root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
. "$repo_root/scripts/lib.sh"

COMPOSE_FILE=$(all_compose_files)
if [ -z "$COMPOSE_FILE" ]; then
  exit 0
fi

# Compose warns when there is nothing to remove, as on a first start, so this
# stops here unless Docker has something from the project.
project=label=com.docker.compose.project=chronicle-demo
found=$(docker ps -aq --filter "$project" &&
  docker volume ls -q --filter "$project" &&
  docker network ls -q --filter "$project")
if [ -z "$found" ]; then
  exit 0
fi
compose down -v --remove-orphans
