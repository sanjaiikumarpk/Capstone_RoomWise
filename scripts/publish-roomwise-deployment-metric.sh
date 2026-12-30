#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 6 ]]; then
  echo "Usage: publish-roomwise-deployment-metric.sh RELEASE_VERSION COMMIT_SHA BUILD_ID START_UTC END_UTC RESULT" >&2
  exit 2
fi

RELEASE_VERSION=$1
COMMIT_SHA=$2
BUILD_ID=$3
START_UTC=$4
END_UTC=$5
RESULT=$6
METRIC_DIR="${ROOMWISE_METRIC_DIR:-/var/lib/node_exporter/textfile_collector}"

validate_timestamp() {
  local value=$1
  [[ "$value" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$ ]] || return 1
  date -u -d "$value" '+%Y-%m-%dT%H:%M:%SZ' >/dev/null 2>&1
}

escape_label() {
  local value=$1
  value=${value//\\/\\\\}
  value=${value//\"/\\\"}
  value=${value//$'\n'/\\n}
  printf '%s' "$value"
}

[[ "$RELEASE_VERSION" =~ ^[A-Za-z0-9._+-]+$ ]] || {
  echo "Invalid release version." >&2
  exit 2
}
[[ "$COMMIT_SHA" =~ ^[0-9a-fA-F]{40}$ ]] || {
  echo "Invalid Git commit SHA." >&2
  exit 2
}
[[ "$BUILD_ID" =~ ^[0-9]{1,20}\.[0-9]{1,10}$ ]] || {
  echo "Invalid GitHub Actions build ID." >&2
  exit 2
}
validate_timestamp "$START_UTC" || {
  echo "Invalid deployment start timestamp." >&2
  exit 2
}
validate_timestamp "$END_UTC" || {
  echo "Invalid deployment end timestamp." >&2
  exit 2
}
[[ "$RESULT" =~ ^(success|failed)$ ]] || {
  echo "Invalid deployment result." >&2
  exit 2
}

COMPLETION_UNIX=$(date -u -d "$END_UTC" '+%s')
START_UNIX=$(date -u -d "$START_UTC" '+%s')
[[ "$COMPLETION_UNIX" -ge "$START_UNIX" ]] || {
  echo "Deployment completion timestamp precedes start timestamp." >&2
  exit 2
}

[[ -d "$METRIC_DIR" ]] || {
  echo "Textfile collector directory does not exist: $METRIC_DIR" >&2
  exit 1
}

metric_group="root"
if getent group prometheus >/dev/null 2>&1; then
  metric_group="prometheus"
elif getent group node_exporter >/dev/null 2>&1; then
  metric_group="node_exporter"
fi

sanitized_build=${BUILD_ID//./-}
if [[ "$RESULT" == "success" ]]; then
  metric_file="$METRIC_DIR/roomwise-deployment-${COMMIT_SHA,,}-${sanitized_build}.prom"
else
  metric_file="$METRIC_DIR/roomwise-deployment-failed-${COMMIT_SHA,,}-${sanitized_build}.prom"
fi

tmp_file=$(mktemp "$METRIC_DIR/.roomwise-deployment.XXXXXX")
trap 'rm -f -- "$tmp_file"' EXIT

release_label=$(escape_label "$RELEASE_VERSION")
sha_label=$(escape_label "${COMMIT_SHA,,}")
build_label=$(escape_label "$BUILD_ID")
result_label=$(escape_label "$RESULT")
start_label=$(escape_label "$START_UTC")
end_label=$(escape_label "$END_UTC")

cat > "$tmp_file" <<EOF
# HELP roomwise_deployment_info RoomWise deployment metadata and completion Unix timestamp.
# TYPE roomwise_deployment_info gauge
roomwise_deployment_info{release_version="$release_label",git_commit_sha="$sha_label",github_actions_build_id="$build_label",deployment_start="$start_label",deployment_timestamp="$end_label",deployment_result="$result_label"} $COMPLETION_UNIX
# HELP roomwise_deployment_duration_seconds RoomWise deployment duration in seconds.
# TYPE roomwise_deployment_duration_seconds gauge
roomwise_deployment_duration_seconds{release_version="$release_label",git_commit_sha="$sha_label",github_actions_build_id="$build_label",deployment_result="$result_label"} $((COMPLETION_UNIX - START_UNIX))
EOF

chown root:"$metric_group" "$tmp_file"
chmod 0644 "$tmp_file"
mv -f -- "$tmp_file" "$metric_file"
trap - EXIT

echo "Published $RESULT deployment metric for commit ${COMMIT_SHA,,} to $metric_file"
