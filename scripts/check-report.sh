#!/bin/sh
# Runs the usage report and checks its output and the curated data behind it.
#
#   check-report.sh
#     Passes when reports/chronicle-usage.json exists and parses, and the
#     curated Workbench user list has rows for both dept-a and dept-b. The user
#     list fills in once someone signs into each Workbench server.
#
#   check-report.sh --sessions
#     Also requires curated Workbench session data for both departments, which
#     needs an R session started on each Workbench server.
#
# Run scripts/refine.sh first, so today's data has been curated.
set -eu

repo_root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
. "$repo_root/scripts/lib.sh"

sessions=false
case ${1:-} in
  '') ;;
  --sessions) sessions=true ;;
  *)
    echo "usage: check-report.sh [--sessions]" >&2
    exit 2
    ;;
esac

sh "$repo_root/scripts/run-report.sh"
compose run --rm -T -e "CHECK_SESSIONS=$sessions" report Rscript /scripts/check-report.R
