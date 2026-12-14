#!/bin/sh
# Creates the Connect administrator "admin" with DEMO_PASSWORD, and an API key
# for it in .state/connect-admin-key. On a new Connect server the first user
# created through the API becomes an administrator, already confirmed, so it
# can sign in without a mail server. The Workbench images create DEMO_USER
# themselves when they start.
set -eu

repo_root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
. "$repo_root/scripts/lib.sh"

connect=http://localhost:3939
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT

# json_field <name>: prints the first string value of that field in the JSON on
# standard input.
json_field() {
  sed -n "s/.*\"$1\":\"\([^\"]*\)\".*/\1/p" | head -n 1
}

# The password as a JSON string body, with backslashes and quotes escaped.
password=$(printf '%s' "$DEMO_PASSWORD" | sed 's/\\/\\\\/g; s/"/\\"/g')

echo "==> Creating the Connect administrator"
curl -fsS -o /dev/null -X POST -H 'Content-Type: application/json' \
  -d "{\"username\":\"admin\",\"password\":\"$password\",\"user_must_set_password\":false,\"email\":\"admin@example.com\",\"first_name\":\"Demo\",\"last_name\":\"Admin\"}" \
  "$connect/__api__/v1/users"

# Signing in sets a session cookie and an RSC-XSRF cookie, which later requests
# send back in the X-RSC-XSRF header.
curl -fsS -o /dev/null -c "$jar" -b "$jar" -X POST -H 'Content-Type: application/json' \
  -d "{\"username\":\"admin\",\"password\":\"$password\"}" \
  "$connect/__login__"
xsrf=$(awk '$6 == "RSC-XSRF" { print $7 }' "$jar")

guid=$(curl -fsS -b "$jar" -H "X-RSC-XSRF: $xsrf" "$connect/__api__/v1/user" | json_field guid)
key=$(curl -fsS -b "$jar" -H "X-RSC-XSRF: $xsrf" -X POST -H 'Content-Type: application/json' \
  -d '{"name":"chronicle-example"}' \
  "$connect/__api__/v1/users/$guid/keys" | json_field key)
if [ -z "$key" ]; then
  echo "couldn't create an API key for the Connect administrator" >&2
  exit 1
fi

mkdir -p "$repo_root/.state"
(umask 077 && printf '%s\n' "$key" >"$repo_root/.state/connect-admin-key")
echo "    API key saved in .state/connect-admin-key"
