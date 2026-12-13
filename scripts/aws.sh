#!/bin/sh
# Runs the AWS CLI against the local S3 stand-in. The aws service sets the
# endpoint, so the arguments are the same ones you would use with real S3.
# It uses the Chronicle server's identity, or the read-only report identity
# when the first arguments are `--as reports`.
#
#   sh scripts/aws.sh s3 ls s3://chronicle-v2/ --recursive
#   sh scripts/aws.sh --as reports s3 ls s3://chronicle-v2/
set -eu

repo_root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
. "$repo_root/scripts/lib.sh"

if [ "${1:-}" = "--as" ]; then
  if [ "${2:-}" != "reports" ]; then
    echo "usage: aws.sh [--as reports] <aws arguments>" >&2
    exit 2
  fi
  shift 2
  compose run --rm -T \
    -e "AWS_ACCESS_KEY_ID=$S3_REPORTS_ACCESS_KEY" \
    -e "AWS_SECRET_ACCESS_KEY=$S3_REPORTS_SECRET_KEY" \
    aws "$@"
else
  compose run --rm -T aws "$@"
fi
