#!/bin/sh
# Checks the data the Chronicle server has written under private/ and hourly/ in
# the bucket.
#
#   check-data.sh
#     Passes when Connect, Workbench and Package Manager data are all there,
#     every department's Environment value appears, and both Workbench servers
#     appear as hosts.
#
#   check-data.sh --host <name> --env <value> --metric <prefix>
#     Passes when at least one row from that host, for a metric starting with
#     that prefix, has that Environment value. Rows from other hosts don't count.
#
# It copies private/ and hourly/ to .state/check-data/ with one sync, as the
# read-only report identity, and reads the files there. Files under both are
# uncompressed CSV. Refinement moves an hour's files from private/ to hourly/,
# so the check reads both.
set -eu

repo_root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
data_dir=$repo_root/.state/check-data

# Column names in the CSV files.
env_col=environment
host_col=host

usage() {
  echo "usage: check-data.sh [--host <name> --env <value> --metric <prefix>]" >&2
  exit 2
}

want_host='' want_env='' want_metric=''
while [ $# -gt 0 ]; do
  case $1 in
    --host) want_host=${2:-} ;;
    --env) want_env=${2:-} ;;
    --metric) want_metric=${2:-} ;;
    *) usage ;;
  esac
  shift 2 || usage
done
if [ -n "$want_host$want_env$want_metric" ] && { [ -z "$want_host" ] || [ -z "$want_env" ] || [ -z "$want_metric" ]; }; then
  usage
fi

mkdir -p "$data_dir/private" "$data_dir/hourly"
sh "$repo_root/scripts/aws.sh" --as reports s3 sync --delete --only-show-errors \
  --exclude '*' --include 'private/*' --include 'hourly/*' s3://chronicle-v2/ /state/check-data/

# Prints one "<metric> <host> <environment>" line for each distinct combination
# in the CSV files. The metric is the path segment after v2/. Fields are split
# with quoted commas respected.
rows() {
  find "$data_dir/private" "$data_dir/hourly" -type f -name '*.csv' -exec awk -v env_col="$env_col" -v host_col="$host_col" '
    function split_csv(line, out,    n, i, c, field, quoted) {
      n = 0; field = ""; quoted = 0
      for (i = 1; i <= length(line); i++) {
        c = substr(line, i, 1)
        if (quoted) {
          if (c == "\"" && substr(line, i + 1, 1) == "\"") { field = field c; i++ }
          else if (c == "\"") quoted = 0
          else field = field c
        } else if (c == "\"") quoted = 1
        else if (c == ",") { out[++n] = field; field = "" }
        else field = field c
      }
      out[++n] = field
      return n
    }
    FNR == 1 {
      e = 0; h = 0
      n = split_csv($0, cols)
      for (i = 1; i <= n; i++) { if (cols[i] == env_col) e = i; if (cols[i] == host_col) h = i }
      metric = FILENAME
      sub(/.*\/v2\//, "", metric)
      sub(/\/.*/, "", metric)
      next
    }
    {
      split_csv($0, vals)
      print metric, (h ? vals[h] : "-"), (e ? vals[e] : "-")
    }' {} + | sort -u
}

found=$(rows)

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

if [ -n "$want_host" ]; then
  printf '%s\n' "$found" | awk -v h="$want_host" -v e="$want_env" -v m="$want_metric" '
    $2 == h && index($1, m) == 1 { seen[$3] = 1 }
    END { for (v in seen) print "  " h " sent " m "* rows with environment " v }'
  printf '%s\n' "$found" | awk -v h="$want_host" -v e="$want_env" -v m="$want_metric" '
    $2 == h && $3 == e && index($1, m) == 1 { ok = 1 } END { exit !ok }' ||
    fail "no $want_metric* rows from $want_host with environment $want_env"
  echo "PASS"
  exit 0
fi

echo "Metrics:      $(printf '%s\n' "$found" | awk '{ print $1 }' | sort -u | tr '\n' ' ')"
echo "Hosts:        $(printf '%s\n' "$found" | awk '$2 != "-" { print $2 }' | sort -u | tr '\n' ' ')"
echo "Environments: $(printf '%s\n' "$found" | awk '$3 != "-" { print $3 }' | sort -u | tr '\n' ' ')"

for prefix in connect_ pwb_ ppm_; do
  printf '%s\n' "$found" | awk -v m="$prefix" 'index($1, m) == 1 { ok = 1 } END { exit !ok }' ||
    fail "no $prefix* data under private/ or hourly/"
done
for env in dept-a dept-b shared; do
  printf '%s\n' "$found" | awk -v e="$env" '$3 == e { ok = 1 } END { exit !ok }' ||
    fail "no rows with environment $env"
done
for host in workbench-a workbench-b; do
  printf '%s\n' "$found" | awk -v h="$host" '$2 == h { ok = 1 } END { exit !ok }' ||
    fail "no rows from host $host"
done
echo "PASS"
