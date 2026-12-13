#!/bin/sh
# Starts the main setup: Posit Team with each product's built-in Chronicle agent
# sending to one Chronicle server.
set -eu

repo_root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
. "$repo_root/scripts/lib.sh"

check_licenses
