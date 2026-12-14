#!/bin/sh
# Runs scripts/usage-report.R in its own R container, with the read-only report
# identity, and writes reports/chronicle-usage.json. The first run installs
# chronicle.reports and its dependencies, which later runs reuse.
set -eu

repo_root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
. "$repo_root/scripts/lib.sh"

mkdir -p "$repo_root/reports"
# compose.yaml marks the package library external, so stop.sh keeps it. Docker
# leaves an existing volume as it is.
docker volume create "chronicle-example_report-library-$R_VERSION" >/dev/null
# The container runs as root, so it hands the file to the calling user. The
# variables expand inside the container.
# shellcheck disable=SC2016
compose run --rm -T -e "HOST_UID=$(id -u)" -e "HOST_GID=$(id -g)" report sh -c '
  Rscript /scripts/usage-report.R s3://chronicle-v2 /reports/chronicle-usage.json &&
    chown "$HOST_UID:$HOST_GID" /reports/chronicle-usage.json'
echo "Usage report: reports/chronicle-usage.json"
