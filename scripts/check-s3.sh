#!/bin/sh
# Checks that the S3 store supports what the Chronicle server needs: the
# conditional writes its refinement lock uses, lifecycle rules by prefix, and a
# read-only identity for the usage report. It runs against the live bucket, so
# it removes its scratch objects before and after.
set -eu

repo_root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
aws_sh="$repo_root/scripts/aws.sh"
bucket=chronicle-v2
key=check/lock
reports_key=check/reports-write

cleanup() {
  sh "$aws_sh" s3api delete-object --bucket "$bucket" --key "$key" >/dev/null 2>&1 || true
  sh "$aws_sh" s3api delete-object --bucket "$bucket" --key "$reports_key" >/dev/null 2>&1 || true
}

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

# Runs an aws.sh command that must fail, and checks its output has the expected
# error code.
expect_error() {
  code=$1
  shift
  if output=$(sh "$aws_sh" "$@" 2>&1); then
    fail "expected $code from: aws $*"
  fi
  case $output in
    *"$code"*) ;;
    *) fail "expected $code from: aws $*, got: $output" ;;
  esac
}

cleanup
trap cleanup EXIT

sh "$aws_sh" s3api put-object --bucket "$bucket" --key "$key" --if-none-match '*' >/dev/null ||
  fail "put-object --if-none-match '*' on a new key"
echo "ok: create-if-absent on a new key succeeds"

expect_error PreconditionFailed s3api put-object --bucket "$bucket" --key "$key" --if-none-match '*'
echo "ok: create-if-absent on an existing key fails with PreconditionFailed"

expect_error PreconditionFailed s3api put-object --bucket "$bucket" --key "$key" --if-match '"wrong"'
echo "ok: write with a wrong ETag fails with PreconditionFailed"

etag=$(sh "$aws_sh" s3api head-object --bucket "$bucket" --key "$key" --query ETag --output text)
sh "$aws_sh" s3api put-object --bucket "$bucket" --key "$key" --if-match "$etag" >/dev/null ||
  fail "put-object --if-match with the current ETag $etag"
echo "ok: write with the current ETag succeeds"

raw=$(sh "$aws_sh" s3api get-bucket-lifecycle-configuration --bucket "$bucket" \
  --query 'Rules[].[Filter.Prefix,Expiration.Days]' --output text) ||
  fail "get-bucket-lifecycle-configuration"
rules=$(printf '%s\n' "$raw" | tr '\t' ' ' | sort | tr '\n' ' ')
expected='curated/ 400 daily/ 400 hourly/ 7 private/ 7 '
[ "$rules" = "$expected" ] || fail "expected lifecycle rules $expected, found $rules"
echo "ok: the bucket's lifecycle rules match config/s3/lifecycle.json"

sh "$aws_sh" --as reports s3 ls "s3://$bucket/" >/dev/null || fail "list with the reports identity"
echo "ok: the reports identity can list"

expect_error AccessDenied --as reports s3api put-object --bucket "$bucket" --key "$reports_key"
echo "ok: the reports identity can't write"

echo "PASS"
