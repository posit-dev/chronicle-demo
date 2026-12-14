#!/bin/sh
# Creates Package Manager's "cran" repository, subscribed to its CRAN source,
# if it doesn't exist. The Workbench servers install R packages from it, so
# installs show up in Package Manager's Chronicle data.
set -eu

repo_root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
. "$repo_root/scripts/lib.sh"

rspm() {
  compose exec -T package-manager /opt/rstudio-pm/bin/rspm "$@"
}

echo "==> Setting up Package Manager's cran repository"
if rspm list | grep -q '^cran '; then
  echo "    already exists"
  exit 0
fi
rspm create repo --name=cran --description='CRAN packages, for the Workbench servers'
rspm subscribe --repo=cran --source=cran
