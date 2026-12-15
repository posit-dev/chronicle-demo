#!/bin/sh
# Creates the keys the legacy V1 agent needs and writes its configuration for
# Connect and both Workbench servers, in legacy-v1/state/<service>/v1-agent.gcfg:
#   - Connect: an API key with the Administrator role. It uses the
#     administrator's key that create-users.sh made.
#   - Workbench: a read-only admin API token for the posit-chronicle-agent user,
#     which the agent package creates.
# The built-in Chronicle needs neither: Workbench gives it a token itself, and
# it doesn't need one for Connect.
set -eu

repo_root=$(CDPATH='' cd -- "$(dirname -- "$0")/../.." && pwd)
COMPOSE_FILE=$repo_root/compose.yaml:$repo_root/legacy-v1/compose.yaml
export COMPOSE_FILE
# shellcheck source=scripts/lib.sh
. "$repo_root/scripts/lib.sh"
state=$repo_root/legacy-v1/state

# write_config <service> <section> <key>
write_config() {
  (umask 077 && cat >"$state/$1/v1-agent.gcfg" <<EOF
; The legacy V1 agent's configuration, written by create-agent-keys.sh.

[Server]
Address = "http://chronicle-v1-server:5252"

[$2]
APIKey = "$3"
; Scrape every 10 seconds, so data appears quickly in the demo.
APIScrapeInterval = 10s
MetricsScrapeInterval = 10s
EOF
  )
}

echo "==> Writing the V1 agent's configuration"
write_config connect Connect "$(cat "$repo_root/.state/connect-admin-key")"
for service in workbench-a workbench-b; do
  # The command prints the token alone on a line, between | characters.
  token=$(compose exec -T "$service" rstudio-server generate-api-token admin 'Posit Chronicle Agent' posit-chronicle-agent --read-only |
    sed -n 's/^| *\([^ |]*\) *|$/\1/p')
  if [ -z "$token" ]; then
    echo "couldn't create a Workbench API token on $service" >&2
    exit 1
  fi
  write_config "$service" Workbench "$token"
done
