#!/bin/sh
# Starts the main setup: Posit Team with each product's built-in Chronicle agent
# sending to one Chronicle server. It always starts clean, removing the
# containers and volumes of any earlier run of either setup, except the usage
# report's R package library.
set -eu

repo_root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
. "$repo_root/scripts/lib.sh"

check_licenses
check_connect_config
sh "$repo_root/scripts/stop.sh"
mkdir -p "$repo_root/.state"

echo "==> Starting the main setup (first start pulls images and can take several minutes)"
compose up -d --wait --wait-timeout 600

sh "$repo_root/scripts/create-users.sh"
sh "$repo_root/scripts/setup-package-manager.sh"

cat <<EOF

Posit Team is running. Each product's Chronicle agent sends to the Chronicle server.

  Service               URL                                          Login
  Connect               http://localhost:3939                        admin / $DEMO_PASSWORD
  Workbench A (dept-a)  http://localhost:8787                        $DEMO_USER / $DEMO_PASSWORD
  Workbench B (dept-b)  http://localhost:8788                        $DEMO_USER / $DEMO_PASSWORD
  Package Manager       http://localhost:4242                        none
  S3 file browser       http://localhost:8888/buckets/chronicle-v2/  none

Check the data with: sh scripts/check-data.sh
Stop everything with: sh scripts/stop.sh
EOF
