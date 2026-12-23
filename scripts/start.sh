#!/bin/sh
# Starts the main setup: Posit Team with each product's built-in Chronicle agent
# sending to one Chronicle server. It always starts clean, removing the
# containers and volumes of any earlier run of either setup, except the usage
# report's R package library.
#
#   start.sh               with the separate Chronicle server
#   start.sh --no-server   without it: each product's built-in Chronicle runs
#                          its own server and stores data in the bucket
set -eu

repo_root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
. "$repo_root/scripts/lib.sh"

no_server=0
case ${1:-} in
  '') ;;
  --no-server) no_server=1 ;;
  *)
    echo "usage: start.sh [--no-server]" >&2
    exit 2
    ;;
esac

check_licenses
# Without a separate server, every product turns its own server on, which is
# what Connect before 2026.11 needs.
if [ "$no_server" -eq 0 ]; then
  check_connect_config
fi
sh "$repo_root/scripts/stop.sh"
mkdir -p "$repo_root/.state"

if [ "$no_server" -eq 1 ]; then
  : >"$no_server_marker"
  COMPOSE_FILE=$repo_root/compose.yaml:$repo_root/no-server/compose.yaml
  layout="Each product's built-in Chronicle stores its data in the bucket."
else
  rm -f "$no_server_marker"
  COMPOSE_FILE=$repo_root/compose.yaml
  layout="Each product's Chronicle agent sends to the Chronicle server."
fi

echo "==> Starting the main setup (first start pulls images and can take several minutes)"
compose up -d --wait --wait-timeout 600

sh "$repo_root/scripts/create-users.sh"

# Workbench B's URL uses 127.0.0.1 because browsers share cookies between ports
# on one host name, so signing in to both servers at localhost signs you out of
# the first.
cat <<EOF

Posit Team is running. $layout

  Service               URL                                          Login
  Connect               http://localhost:3939                        admin / $DEMO_PASSWORD
  Workbench A (dept-a)  http://localhost:8787                        $DEMO_USER / $DEMO_PASSWORD
  Workbench B (dept-b)  http://127.0.0.1:8788                        $DEMO_USER / $DEMO_PASSWORD
  Package Manager       http://localhost:4242                        none
  S3 file browser       http://localhost:8888/buckets/chronicle-v2/  none

Check the data with: sh scripts/check-data.sh
Stop everything with: sh scripts/stop.sh
EOF
