# Shared helpers for the setup scripts. POSIX sh can't find the location of a
# sourced file, so each script sets repo_root from its own path before sourcing
# this one.
: "${repo_root:?set repo_root before sourcing lib.sh}"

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

# Docker Compose reads COMPOSE_FILE, a colon-separated list, so paths with spaces
# work. The main setup uses compose.yaml alone. The legacy setup adds its overlay.
: "${COMPOSE_FILE:=$repo_root/compose.yaml}"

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

compose() {
  PRODUCT_ARCH=$(product_arch) || exit 1
  export PRODUCT_ARCH COMPOSE_FILE
  docker compose -p chronicle-example --env-file "$repo_root/.env" "$@"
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
