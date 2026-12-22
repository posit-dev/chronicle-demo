#!/bin/sh
# Runs one step of moving the legacy V1 setup to the Chronicle built into each
# product, sending to a separate Chronicle server. legacy-v1/README.md explains
# each step and the matching commands on real hosts.
#
#   migrate-step.sh inventory          1. list each server's versions and agent
#   migrate-step.sh v2-server          2. start the new server beside the V1 server
#   migrate-step.sh connect            3. move Connect
#   migrate-step.sh workbench-a        4. move Workbench A
#   migrate-step.sh workbench-b        5. move Workbench B
#   migrate-step.sh package-manager    6. turn on Package Manager's Chronicle
#   migrate-step.sh check              7. check the new server's data and report
#   migrate-step.sh retire-v1          8. remove the V1 server
#   migrate-step.sh restart <service>  restart one product and check its log
set -eu

repo_root=$(CDPATH='' cd -- "$(dirname -- "$0")/../.." && pwd)
COMPOSE_FILE=$repo_root/compose.yaml:$repo_root/legacy-v1/compose.yaml
CONFIG_DIR=$repo_root/legacy-v1/state
export COMPOSE_FILE CONFIG_DIR
# shellcheck source=scripts/lib.sh
. "$repo_root/scripts/lib.sh"
state=$CONFIG_DIR
scripts=$repo_root/scripts

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

# Lines in a product's logs that mean its Chronicle didn't start. The product
# itself keeps running, so its healthcheck doesn't show this.
startup_error='Chronicle exited with error|Failed to start Chronicle|failed to run collector|failed to start services|Stopping attempts to launch .*chronicle'

# Prints one inventory row for a service, from commands a real host would run.
inventory_row() {
  # The script runs inside the container, so its variables expand there.
  # shellcheck disable=SC2016
  compose exec -T "$1" sh -c '
    case $1 in
      connect)
        version=$(/opt/rstudio-connect/bin/connect --version 2>&1 | sed -n "s/^Version: //p")
        chronicle=/opt/rstudio-connect/ext/chronicle-$(dpkg --print-architecture) ;;
      workbench-*)
        version=$(rstudio-server version 2>&1 | cut -d" " -f1)
        chronicle=/usr/lib/rstudio-server/bin/posit-chronicle ;;
      package-manager)
        version=$(/opt/rstudio-pm/bin/rstudio-pm --version 2>&1 | sed -n "s/^Version: //p")
        chronicle=/opt/rstudio-pm/bin/chronicle-$(dpkg --print-architecture) ;;
    esac
    bundled=$("$chronicle" version 2>&1 | sed -n "s/^Chronicle Version //p")
    if dpkg-query -W -f="\${Status}" posit-chronicle-agent 2>/dev/null | grep -q "ok installed"; then
      agent=yes
      environment=$(sed -n "s/^ *Environment *= *//p" /etc/posit-chronicle-agent/posit-chronicle-agent.gcfg 2>/dev/null | tr -d "\"")
    else
      agent=no
      environment=
    fi
    if curl -s -o /dev/null -m 3 http://chronicle-server:5252/; then reach=yes; else reach=no; fi
    printf "%-16s %-16s %-22s %-10s %-9s %-12s %s\n" "$1" "$(hostname)" "$version" "$bundled" "$agent" "${environment:-unset}" "$reach"
  ' sh "$1"
}

inventory() {
  printf '%-16s %-16s %-22s %-10s %-9s %-12s %s\n' \
    Service 'Host name' Version Chronicle 'V1 agent' Environment 'Reaches chronicle-server:5252'
  for service in connect workbench-a workbench-b package-manager; do
    inventory_row "$service"
  done
}

v2_server() {
  echo "==> Starting the S3 stand-in, the new bucket and the Chronicle server beside the V1 server"
  compose up -d --wait chronicle-server
  sh "$scripts/check-s3.sh"
  sh "$scripts/check-server.sh"
  echo "==> Checking that every host still sends to the V1 server"
  for host in connect workbench-a workbench-b; do
    out=$(sh "$repo_root/legacy-v1/scripts/check-v1.sh" --host "$host") || exit 1
    printf '%s\n' "$out" | tail -n 1
  done
}

# Waits up to 5 minutes for a service's healthcheck to pass.
wait_healthy() {
  tries=0
  until [ "$(compose ps --format '{{.Health}}' "$1")" = healthy ]; do
    tries=$((tries + 1))
    [ "$tries" -lt 60 ] || fail "$1 didn't become healthy"
    sleep 5
  done
}

# Restarts a service, waits for it, and fails if its logs since the restart
# show Chronicle failing to start. Workbench writes Chronicle's own log to a
# file, so that file is read too. The file is missing until Chronicle first runs,
# which is an error only when the built-in Chronicle is on.
restart() {
  service=$1
  log=/var/log/rstudio/rstudio-server/chronicle.log
  case $service in
    workbench-*) before=$(compose exec -T "$service" sh -c "wc -l 2>/dev/null <$log || echo 0") ;;
  esac
  since=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  echo "==> Restarting $service"
  compose restart "$service" >/dev/null
  wait_healthy "$service"
  # Chronicle starts a few seconds after the product.
  sleep 15
  output=$(compose logs --no-log-prefix --since "$since" "$service" 2>&1)
  case $service in
    workbench-*)
      if compose exec -T "$service" test -f "$log"; then
        output="$output
$(compose exec -T "$service" tail -n "+$((before + 1))" "$log")"
      elif grep -q '^chronicle-enabled=1' "$state/$service/additions.conf"; then
        fail "Chronicle didn't start on $service: it has no log at $log"
      fi
      ;;
  esac
  errors=$(printf '%s\n' "$output" | grep -E "$startup_error" || true)
  if [ -n "$errors" ]; then
    printf '%s\n' "$errors" >&2
    fail "Chronicle didn't start on $service"
  fi
  echo "    $service is running, with no Chronicle startup errors"
}

move_host() {
  service=$1
  echo "==> Removing the V1 agent from $service"
  # The script runs inside the container, so its variables expand there.
  # shellcheck disable=SC2016
  compose exec -T "$service" sh -c '
    if dpkg-query -W -f="\${Status}" posit-chronicle-agent 2>/dev/null | grep -q "ok installed"; then
      apt-get remove -y posit-chronicle-agent >/dev/null
    fi
    pkill chronicle-agent || true'
  echo "==> Turning on the built-in Chronicle in $service"
  cp "$repo_root/config/$service/"* "$state/$service/"
  rm -f "$state/$service/v1-agent.gcfg"
  if [ "$service" = connect ]; then
    connect_workaround
  fi
  restart "$service"
}

# Connect before 2026.11 waits for a socket that Chronicle creates only when its
# server runs, and stops Chronicle when it doesn't appear. On those releases,
# chronicle-local.gcfg turns the server on. It stays idle, and the agent still
# sends everything to Address.
connect_workaround() {
  version=$(compose exec -T connect /opt/rstudio-connect/bin/connect --version 2>&1 | sed -n 's/^Version: //p')
  if [ "$(release_month "$version")" -lt 202611 ]; then
    sed -i.bak 's/^Enabled = false$/Enabled = true/' "$state/connect/chronicle-local.gcfg"
    rm -f "$state/connect/chronicle-local.gcfg.bak"
    echo "    Connect $version is older than 2026.11, so chronicle-local.gcfg sets [Server] Enabled = true"
  fi
}

check() {
  sh "$scripts/check-server.sh"
  sh "$scripts/check-data.sh"
  sh "$scripts/refine.sh"
  sh "$scripts/check-report.sh" --sessions
}

retire_v1() {
  echo "==> Checking that no V1 agent remains"
  for service in connect workbench-a workbench-b; do
    # The script runs inside the container, so its variables expand there.
    # shellcheck disable=SC2016
    compose exec -T "$service" sh -c '
      ! pgrep chronicle-agent >/dev/null &&
        ! dpkg-query -W -f="\${Status}" posit-chronicle-agent 2>/dev/null | grep -q "ok installed"' ||
      fail "the V1 agent is still on $service"
  done
  echo "==> Stopping and removing the V1 server. Its data stays in the chronicle-v1-data volume."
  compose stop chronicle-v1-server
  compose rm -f chronicle-v1-server
}

case ${1:-} in
  inventory) inventory ;;
  v2-server) v2_server ;;
  connect | workbench-a | workbench-b) move_host "$1" ;;
  package-manager)
    echo "==> Turning on the built-in Chronicle in package-manager"
    cp "$repo_root/config/package-manager/"* "$state/package-manager/"
    restart package-manager
    ;;
  check) check ;;
  retire-v1) retire_v1 ;;
  restart) restart "${2:?usage: migrate-step.sh restart <service>}" ;;
  *)
    sed -n '2,15s/^# \{0,1\}//p' "$0" >&2
    exit 2
    ;;
esac
