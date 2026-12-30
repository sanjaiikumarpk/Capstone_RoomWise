#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PUBLISHER="$ROOT_DIR/scripts/publish-roomwise-deployment-metric.sh"
TEST_DIR=$(mktemp -d)
trap 'rm -rf -- "$TEST_DIR"' EXIT

export ROOMWISE_METRIC_DIR="$TEST_DIR"
"$PUBLISHER" \
  '1.2.3' \
  '0123456789abcdef0123456789abcdef01234567' \
  '52733391752.1' \
  '2026-12-30T20:00:00Z' \
  '2026-12-30T20:00:45Z' \
  success >/dev/null

metric_file="$TEST_DIR/roomwise-deployment-0123456789abcdef0123456789abcdef01234567-52733391752-1.prom"
[[ -f "$metric_file" ]]
grep -q '^roomwise_deployment_info{' "$metric_file"
grep -q 'release_version="1.2.3"' "$metric_file"
grep -q 'git_commit_sha="0123456789abcdef0123456789abcdef01234567"' "$metric_file"
grep -q 'github_actions_build_id="52733391752.1"' "$metric_file"
grep -q 'deployment_timestamp="2026-12-30T20:00:45Z"' "$metric_file"
grep -Eq 'deployment_result="success"\} [0-9]+$' "$metric_file"
grep -q 'roomwise_deployment_duration_seconds.*} 45$' "$metric_file"

if "$PUBLISHER" 'bad version' 'not-a-sha' 'bad' 'bad' 'bad' failed >/dev/null 2>&1; then
  echo "Invalid metadata was accepted." >&2
  exit 1
fi

"$PUBLISHER" \
  '2.0.0' \
  'abcdef0123456789abcdef0123456789abcdef01' \
  '52733391753.2' \
  '2026-12-30T21:00:00Z' \
  '2026-12-30T21:00:10Z' \
  failed >/dev/null

failed_file="$TEST_DIR/roomwise-deployment-failed-abcdef0123456789abcdef0123456789abcdef01-52733391753-2.prom"
[[ -f "$failed_file" ]]
grep -q 'deployment_result="failed"' "$failed_file"

PAYLOAD_FILE="$TEST_DIR/roomwise-metric-payload.sh"
WORKFLOW_FILE="$ROOT_DIR/.github/workflows/ci-cd.yml"

grep -Fq "publisher=\$(mktemp)" "$WORKFLOW_FILE"
grep -Fq 'rm -f --' "$WORKFLOW_FILE"
grep -Fq 'ROOMWISE_METRIC_PUBLISHER' "$WORKFLOW_FILE"

{
  printf '#!/bin/bash\n'
  printf 'set -euo pipefail\n'
  printf 'export RELEASE_VERSION=%q\n' '1.2.3'
  printf 'export COMMIT_SHA=%q\n' '0123456789abcdef0123456789abcdef01234567'
  printf 'export BUILD_ID=%q\n' '52733391752.1'
  printf 'export START_UTC=%q\n' '2026-12-30T20:00:00Z'
  printf 'export END_UTC=%q\n' '2026-12-30T20:00:45Z'
  printf 'publisher=$(mktemp)\n'
  printf "trap 'rm -f -- \"\$publisher\"' EXIT\n"
  printf "cat > \"\$publisher\" <<'ROOMWISE_METRIC_PUBLISHER'\n"
  cat "$PUBLISHER"
  printf '\nROOMWISE_METRIC_PUBLISHER\n'
  printf 'bash -euo pipefail "$publisher" "$RELEASE_VERSION" "$COMMIT_SHA" "$BUILD_ID" "$START_UTC" "$END_UTC" success\n'
} > "$PAYLOAD_FILE"

bash -n "$PAYLOAD_FILE"
grep -Fq 'publisher=$(mktemp)' "$PAYLOAD_FILE"
grep -Fq "trap 'rm -f -- \"\$publisher\"' EXIT" "$PAYLOAD_FILE"
grep -Fq "cat > \"\$publisher\" <<'ROOMWISE_METRIC_PUBLISHER'" "$PAYLOAD_FILE"
grep -Fq 'bash -euo pipefail "$publisher" "$RELEASE_VERSION" "$COMMIT_SHA" "$BUILD_ID" "$START_UTC" "$END_UTC" success' "$PAYLOAD_FILE"

REMOTE_TMP_DIR="$TEST_DIR/remote-tmp"
PAYLOAD_METRIC_DIR="$TEST_DIR/remote-metrics"
mkdir -p "$REMOTE_TMP_DIR" "$PAYLOAD_METRIC_DIR"

env \
  TMPDIR="$REMOTE_TMP_DIR" \
  ROOMWISE_METRIC_DIR="$PAYLOAD_METRIC_DIR" \
  bash "$PAYLOAD_FILE"

payload_metric_file="$PAYLOAD_METRIC_DIR/roomwise-deployment-0123456789abcdef0123456789abcdef01234567-52733391752-1.prom"
[[ -f "$payload_metric_file" ]]
grep -q 'release_version="1.2.3"' "$payload_metric_file"
grep -q 'git_commit_sha="0123456789abcdef0123456789abcdef01234567"' "$payload_metric_file"
grep -q 'github_actions_build_id="52733391752.1"' "$payload_metric_file"
grep -q 'deployment_result="success"' "$payload_metric_file"

if find "$REMOTE_TMP_DIR" -mindepth 1 -print -quit | grep -q .; then
  echo "Temporary publisher script was not removed after payload execution." >&2
  exit 1
fi

echo "Deployment metric publisher tests passed."
