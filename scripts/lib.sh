# Shared helpers for the setup scripts. POSIX sh can't find the location of a
# sourced file, so each script sets repo_root from its own path before sourcing
# this one.
: "${repo_root:?set repo_root before sourcing lib.sh}"

# The Docker Compose project name. stop.sh also finds the project's containers,
# volumes, and networks by it.
project_name=chronicle-demo

# Loads .env into the shell, keeping any value already set in the environment,
# which is how Docker Compose treats the same file.
load_env() {
  while IFS= read -r line || [ -n "$line" ]; do
    case $line in
      '' | '#'*) continue ;;
    esac
    key=${line%%=*}
    value=${line#*=}
    if eval "[ -z \"\${$key+set}\" ]"; then
      export "$key=$value"
    fi
  done <"$repo_root/.env"
}
load_env

# scripts/start.sh --no-server leaves this file, so the other scripts layer the
# same overlay that start.sh did.
no_server_marker=$repo_root/.state/no-server

# Docker Compose reads COMPOSE_FILE, a colon-separated list, so paths with spaces
# work. The main setup uses compose.yaml, plus the no-server overlay after
# start.sh --no-server. The legacy setup sets its own list before sourcing this.
if [ -z "${COMPOSE_FILE:-}" ]; then
  COMPOSE_FILE=$repo_root/compose.yaml
  if [ -f "$no_server_marker" ]; then
    COMPOSE_FILE=$COMPOSE_FILE:$repo_root/no-server/compose.yaml
  fi
fi

product_arch() {
  case $(uname -m) in
    x86_64 | amd64) echo amd64 ;;
    arm64 | aarch64) echo arm64 ;;
    *)
      echo "unsupported machine architecture: $(uname -m)" >&2
      exit 1
      ;;
  esac
}

check_licenses() {
  missing=0
  for file in "$CONNECT_LICENSE_FILE" "$WORKBENCH_LICENSE_FILE" "$PACKAGE_MANAGER_LICENSE_FILE"; do
    case $file in
      /*) path=$file ;;
      *) path=$repo_root/${file#./} ;;
    esac
    if [ ! -f "$path" ]; then
      echo "missing license file: $path" >&2
      missing=1
    fi
  done
  if [ "$missing" -ne 0 ]; then
    echo "see licenses/README.md" >&2
    exit 1
  fi
}

# release_month <version>: prints a product release such as 2026.09.0 as 202609,
# for comparing releases.
release_month() {
  printf '%s\n' "$1" | awk -F. '{ printf "%d%02d\n", $1, $2 }'
}

# Connect before 2026.11 stops a Chronicle that runs as an agent only, so its
# chronicle-local.gcfg needs [Server] Enabled = true (see README.md). Exits when
# CONNECT_VERSION is older and Connect's config still turns the server off.
check_connect_config() {
  if [ "$(release_month "$CONNECT_VERSION")" -lt 202611 ] &&
    grep -q '^Enabled = false' "$repo_root/config/connect/chronicle-local.gcfg"; then
    echo "error: Connect $CONNECT_VERSION stops Chronicle when [Server] Enabled = false." >&2
    echo "       Set Enabled = true in config/connect/chronicle-local.gcfg (see README.md)." >&2
    exit 1
  fi
}

# json_field <name>: prints the string value of that field in the JSON on
# standard input. If a line has the field more than once, it prints the last one.
json_field() {
  sed -n "s/.*\"$1\":\"\([^\"]*\)\".*/\1/p" | head -n 1
}

# During the legacy migration, scripts that load only compose.yaml would warn that
# the V1 server is an orphan and suggest removing it. COMPOSE_IGNORE_ORPHANS
# hides that warning.
compose() {
  PRODUCT_ARCH=$(product_arch) || exit 1
  COMPOSE_IGNORE_ORPHANS=true
  export PRODUCT_ARCH COMPOSE_FILE COMPOSE_IGNORE_ORPHANS
  docker compose -p "$project_name" --env-file "$repo_root/.env" "$@"
}

# Prints the services that run a Chronicle server: every product when
# COMPOSE_FILE has the no-server overlay, and otherwise the separate server. It
# reads COMPOSE_FILE rather than the marker, so the legacy scripts, which set
# their own list, always get the separate server. Each server compacts only its
# own data, so only the last refinement aggregates the data of every product.
# Connect comes last.
chronicle_servers() {
  case :$COMPOSE_FILE: in
    *":$repo_root/no-server/compose.yaml:"*)
      echo workbench-a workbench-b package-manager connect
      ;;
    *)
      echo chronicle-server
      ;;
  esac
}

# chronicle_cli <service> <subcommand> [args]: runs a chronicle subcommand in that
# service, as the user that runs its Chronicle, with the configuration Chronicle
# runs with there.
chronicle_cli() {
  service=$1
  subcommand=$2
  shift 2
  case $service in
    chronicle-server)
      user=1000
      binary=/usr/bin/chronicle
      config=/etc/posit-chronicle/posit-chronicle.gcfg
      ;;
    connect)
      user=posit-chronicle
      binary=/opt/rstudio-connect/ext/chronicle-$(product_arch)
      config=/etc/rstudio-connect/chronicle/connect-chronicle.gcfg
      ;;
    workbench-*)
      user=rstudio-server
      binary=/usr/lib/rstudio-server/bin/posit-chronicle
      config=/var/lib/rstudio-server/chronicle.gcfg
      ;;
    package-manager)
      user=rstudio-pm
      binary=/opt/rstudio-pm/bin/chronicle-$(product_arch)
      config=/etc/rstudio-pm/chronicle/package-manager-chronicle.gcfg
      ;;
    *)
      echo "no Chronicle server in service: $service" >&2
      exit 2
      ;;
  esac
  compose exec -T -u "$user" "$service" "$binary" "$subcommand" -c "$config" "$@"
}

# Prints a COMPOSE_FILE value with every setup's compose file that exists, or
# nothing when there are none.
all_compose_files() {
  files=''
  for file in "$repo_root/compose.yaml" "$repo_root/legacy-v1/compose.yaml"; do
    if [ -f "$file" ]; then
      files=${files:+$files:}$file
    fi
  done
  printf '%s' "$files"
}
