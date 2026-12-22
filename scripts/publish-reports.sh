#!/bin/sh
# Publishes the three chronicle.reports dashboards (usage, Connect, and
# Workbench) to the demo's Connect, as the administrator that create-users.sh
# set up. Each dashboard reads the bucket with the read-only report identity.
# Running it again redeploys the same three content items, whose IDs it keeps
# in .state/.
#
# The app code comes from the chronicle.reports release that
# CHRONICLE_REPORTS_VERSION sets. The first deploy installs the R packages of
# the dashboards from the demo's Package Manager and takes about a minute.
set -eu

repo_root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
. "$repo_root/scripts/lib.sh"

connect=http://localhost:3939
key_file=$repo_root/.state/connect-admin-key
if [ ! -f "$key_file" ]; then
  echo "missing $key_file: start the setup with sh scripts/start.sh" >&2
  exit 1
fi
auth="Authorization: Key $(cat "$key_file")"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# api <method> <path> [curl args]: calls the Connect API and prints the response.
api() {
  method=$1 path=$2
  shift 2
  curl -fsS -X "$method" -H "$auth" "$@" "$connect/__api__$path"
}

echo "==> Downloading chronicle.reports $CHRONICLE_REPORTS_VERSION"
curl -fsSL -o "$work/reports.tar.gz" \
  "https://github.com/posit-dev/chronicle-reports/archive/refs/tags/v$CHRONICLE_REPORTS_VERSION.tar.gz"
tar -xzf "$work/reports.tar.gz" -C "$work"
apps=$work/chronicle-reports-$CHRONICLE_REPORTS_VERSION/inst/apps

# The dashboards read the bucket as the read-only report identity.
# AWS_ENDPOINT_URL points Arrow at the local S3 stand-in.
environment="[
  {\"name\": \"CHRONICLE_BASE_PATH\", \"value\": \"s3://chronicle-v2\"},
  {\"name\": \"AWS_ACCESS_KEY_ID\", \"value\": \"$S3_REPORTS_ACCESS_KEY\"},
  {\"name\": \"AWS_SECRET_ACCESS_KEY\", \"value\": \"$S3_REPORTS_SECRET_KEY\"},
  {\"name\": \"AWS_ENDPOINT_URL\", \"value\": \"http://s3:8333\"},
  {\"name\": \"AWS_REGION\", \"value\": \"us-east-1\"}
]"

# publish <app> <title>: creates the content item if this Connect server doesn't
# have it yet, sets its environment, and deploys the app's bundle. The content
# is found by its saved ID, because Connect renames the Connect and Workbench
# dashboards after the Gallery extensions their bundles declare.
publish() {
  app=$1 title=$2
  echo "==> Publishing $title"

  guid_file=$repo_root/.state/report-$app.guid
  guid=''
  if [ -s "$guid_file" ]; then
    guid=$(cat "$guid_file")
    # A new Connect server, after start.sh, no longer has the saved item.
    if ! api GET "/v1/content/$guid" -o /dev/null 2>/dev/null; then
      guid=''
    fi
  fi
  if [ -z "$guid" ]; then
    guid=$(api POST /v1/content -H 'Content-Type: application/json' \
      -d "{\"name\": \"chronicle-$app\", \"title\": \"$title\", \"access_type\": \"logged_in\"}" |
      json_field guid)
    if [ -z "$guid" ]; then
      echo "FAIL: couldn't create the content item for $title" >&2
      echo "      A 409 error means Connect already has an item named chronicle-$app" >&2
      echo "      whose ID isn't in $guid_file. Delete that item" >&2
      echo "      in Connect at $connect/connect/#/content, then run this script again." >&2
      exit 1
    fi
    printf '%s\n' "$guid" >"$guid_file"
  fi
  api PATCH "/v1/content/$guid/environment" -o /dev/null \
    -H 'Content-Type: application/json' -d "$environment"

  # COPYFILE_DISABLE keeps macOS tar from adding ._ metadata files.
  COPYFILE_DISABLE=1 tar -czf "$work/$app.tar.gz" -C "$apps/$app" .
  bundle=$(api POST "/v1/content/$guid/bundles" \
    -H 'Content-Type: application/gzip' --data-binary "@$work/$app.tar.gz" | json_field id)
  if [ -z "$bundle" ]; then
    echo "FAIL: uploading the bundle for $title" >&2
    exit 1
  fi
  task=$(api POST "/v1/content/$guid/deploy" -H 'Content-Type: application/json' \
    -d "{\"bundle_id\": \"$bundle\"}" | json_field task_id)
  if [ -z "$task" ]; then
    echo "FAIL: starting the deploy of $title" >&2
    exit 1
  fi

  # Each request waits up to 10 seconds for the task to finish. The script gives
  # up after 15 minutes.
  deadline=$(($(date +%s) + 900))
  while :; do
    status=$(api GET "/v1/tasks/$task?wait=10")
    case $status in
      *'"finished":true'*) break ;;
    esac
    if [ "$(date +%s)" -ge "$deadline" ]; then
      echo "FAIL: deploying $title didn't finish within 15 minutes" >&2
      echo "      See the log at $connect/connect/#/apps/$guid/logs" >&2
      exit 1
    fi
  done
  case $status in
    *'"code":0'*) ;;
    *)
      echo "FAIL: deploying $title: $(printf '%s' "$status" | json_field error)" >&2
      echo "      See the log at $connect/connect/#/apps/$guid/logs" >&2
      exit 1
      ;;
  esac
  echo "    $connect/content/$guid/"
}

publish usage "Chronicle Usage Report"
publish connect "Chronicle Connect Dashboard"
publish workbench "Chronicle Workbench Dashboard"

cat <<EOF

Sign in to Connect at $connect as admin / $DEMO_PASSWORD to open the dashboards.
They show data that the Chronicle server has curated. To curate today's data
now, run sh scripts/refine.sh, then reload the dashboards.
EOF
