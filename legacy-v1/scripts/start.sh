#!/bin/sh
# Starts the legacy V1 setup: the products with the separately installed V1
# agent sending to the V1 Chronicle server. It always starts clean, removing
# the containers and volumes of any earlier run of either setup, except the
# usage report's R package library, and the files an earlier migration copied
# into legacy-v1/state/.
set -eu

repo_root=$(CDPATH='' cd -- "$(dirname -- "$0")/../.." && pwd)
COMPOSE_FILE=$repo_root/compose.yaml:$repo_root/legacy-v1/compose.yaml
CONFIG_DIR=$repo_root/legacy-v1/state
export COMPOSE_FILE CONFIG_DIR
# shellcheck source=scripts/lib.sh
. "$repo_root/scripts/lib.sh"

check_licenses
sh "$repo_root/scripts/stop.sh"
rm -rf "$CONFIG_DIR"
cp -R "$repo_root/legacy-v1/config" "$CONFIG_DIR"
mkdir -p "$repo_root/.state"
# Clears the layout that scripts/start.sh --no-server leaves behind, so a later
# scripts/compose.sh doesn't layer the no-server overlay over this setup.
rm -f "$no_server_marker"

echo "==> Starting the legacy V1 setup (first start pulls images and can take several minutes)"
compose up -d --wait --wait-timeout 600 chronicle-v1-server connect workbench-a workbench-b package-manager

sh "$repo_root/scripts/create-users.sh"
sh "$repo_root/legacy-v1/scripts/create-agent-keys.sh"

echo "==> Restarting Connect and Workbench so the V1 agent starts with its keys"
compose restart connect workbench-a workbench-b
compose up -d --wait --wait-timeout 600 chronicle-v1-server connect workbench-a workbench-b package-manager

# Workbench B's URL uses 127.0.0.1 so that both Workbench sign-ins last (see
# scripts/start.sh).
cat <<EOF

The legacy V1 setup is running. The V1 agent in Connect and in each Workbench
server sends to the V1 Chronicle server. Package Manager sends nothing.

  Service               URL                     Login
  Connect               http://localhost:3939   admin / $DEMO_PASSWORD
  Workbench A (dept-a)  http://localhost:8787   $DEMO_USER / $DEMO_PASSWORD
  Workbench B (dept-b)  http://127.0.0.1:8788   $DEMO_USER / $DEMO_PASSWORD
  Package Manager       http://localhost:4242   none

Check the V1 server with: sh legacy-v1/scripts/check-v1.sh
Move to the Chronicle server step by step with legacy-v1/scripts/migrate-step.sh (see legacy-v1/README.md).
Stop everything with: sh scripts/stop.sh
EOF
