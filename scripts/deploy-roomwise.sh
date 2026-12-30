#!/usr/bin/env bash
set -euo pipefail

: "${RELEASE_SHA:?RELEASE_SHA is required}"
: "${RELEASE_STORAGE_ACCOUNT:?RELEASE_STORAGE_ACCOUNT is required}"
: "${RELEASE_CONTAINER:?RELEASE_CONTAINER is required}"
: "${VM_IDENTITY_CLIENT_ID:?VM_IDENTITY_CLIENT_ID is required}"
: "${DEPLOYMENT_BUILD_ID:?DEPLOYMENT_BUILD_ID is required}"

[[ "$RELEASE_SHA" =~ ^[0-9a-f]{40}$ ]] || { echo "Invalid release commit SHA." >&2; exit 2; }
[[ "$RELEASE_STORAGE_ACCOUNT" =~ ^[a-z0-9]{3,24}$ ]] || { echo "Invalid storage account name." >&2; exit 2; }
[[ "$RELEASE_CONTAINER" =~ ^[a-z0-9-]{3,63}$ ]] || { echo "Invalid Blob container name." >&2; exit 2; }
[[ "$VM_IDENTITY_CLIENT_ID" =~ ^[0-9a-fA-F-]{36}$ ]] || { echo "Invalid VM managed identity client ID." >&2; exit 2; }
[[ "$DEPLOYMENT_BUILD_ID" =~ ^[0-9]{1,20}\.[0-9]{1,10}$ ]] || { echo "Invalid deployment build ID." >&2; exit 2; }

for command_name in curl python3 sha256sum flock nginx systemctl; do
  command -v "$command_name" >/dev/null 2>&1 || {
    echo "Required command is unavailable: $command_name" >&2
    exit 1
  }
done

BASE_DIR=/var/www/roomwise
RELEASES_DIR="$BASE_DIR/releases"
CURRENT_LINK="$BASE_DIR/current"
LOG_FILE=/var/log/roomwise-deployments.log
ZIP_NAME="roomwise-${RELEASE_SHA}.zip"
STARTED_UTC=$(date -u '+%Y-%m-%dT%H:%M:%SZ')
PREVIOUS_RELEASE=none
PREVIOUS_RELEASE_PATH=
RELEASE_VERSION=unknown
SWITCHED=0
DEPLOYMENT_SUCCEEDED=0
WORK_DIR=
STAGING_DIR=
STAGING_CREATED=0

mkdir -p /var/log
exec 9>/run/lock/roomwise-deploy.lock
flock -n 9 || { echo "Another RoomWise deployment is running." >&2; exit 1; }

log() {
  local timestamp
  timestamp=$(date -u '+%Y-%m-%dT%H:%M:%SZ')
  printf '%s %s\n' "$timestamp" "$*" | tee -a "$LOG_FILE"
}

validate_release_directory() {
  python3 - "$1" <<'PY'
import json
import pathlib
import sys

release_dir = pathlib.Path(sys.argv[1]).resolve(strict=True)
if not release_dir.is_dir():
    raise SystemExit("Release path is not a directory.")

required = {"index.html", "styles.css", "app.js", "logic.js", "health.json", "version.json"}
missing = sorted(name for name in required if not (release_dir / name).is_file())
if missing:
    raise SystemExit(f"Release is missing required application files: {missing}")

with (release_dir / "version.json").open(encoding="utf-8") as version_file:
    version = json.load(version_file)
if not isinstance(version.get("commit"), str) or not version["commit"]:
    raise SystemExit("Release version metadata has no commit SHA.")
if not isinstance(version.get("version"), str) or not version["version"]:
    raise SystemExit("Release version metadata has no version.")

with (release_dir / "health.json").open(encoding="utf-8") as health_file:
    health = json.load(health_file)
if health != {"status": "ok", "application": "RoomWise"}:
    raise SystemExit("Release health metadata is invalid.")
PY
}

verify_release_endpoints() {
  local release_path=$1
  local health_response
  local version_response

  curl --fail --silent --show-error --max-time 10 http://127.0.0.1/ >/dev/null || return 1
  health_response=$(curl --fail --silent --show-error --max-time 10 http://127.0.0.1/health.json) || return 1
  version_response=$(curl --fail --silent --show-error --max-time 10 http://127.0.0.1/version.json) || return 1

  python3 - "$release_path/version.json" "$health_response" "$version_response" <<'PY'
import json
import pathlib
import sys

version_path = pathlib.Path(sys.argv[1])
health_response = json.loads(sys.argv[2])
served_version = json.loads(sys.argv[3])
with version_path.open(encoding="utf-8") as version_file:
    release_version = json.load(version_file)

if health_response != {"status": "ok", "application": "RoomWise"}:
    raise SystemExit("Health endpoint returned unexpected content.")
if served_version.get("commit") != release_version.get("commit"):
    raise SystemExit("Version endpoint commit does not match the release.")
if served_version.get("version") != release_version.get("version"):
    raise SystemExit("Version endpoint version does not match the release.")
PY
}

restore_previous_release() {
  local restore_link="$BASE_DIR/.current-rollback-${DEPLOYMENT_BUILD_ID}"
  if [[ "$PREVIOUS_RELEASE" != releases/* || -z "$PREVIOUS_RELEASE_PATH" || ! -d "$PREVIOUS_RELEASE_PATH" ]]; then
    log "rollback_verified=false previous_release=$PREVIOUS_RELEASE reason=previous_release_unavailable"
    return 1
  fi

  if ! validate_release_directory "$PREVIOUS_RELEASE_PATH"; then
    log "rollback_verified=false previous_release=$PREVIOUS_RELEASE reason=previous_release_invalid"
    return 1
  fi
  if ! ln -s "$PREVIOUS_RELEASE" "$restore_link" || ! mv -Tf "$restore_link" "$CURRENT_LINK"; then
    log "rollback_verified=false previous_release=$PREVIOUS_RELEASE reason=symlink_restore_failed"
    return 1
  fi
  if ! nginx -t || ! systemctl reload nginx || ! systemctl is-active --quiet nginx; then
    log "rollback_verified=false previous_release=$PREVIOUS_RELEASE reason=nginx_recovery_failed"
    return 1
  fi
  if ! verify_release_endpoints "$PREVIOUS_RELEASE_PATH"; then
    log "rollback_verified=false previous_release=$PREVIOUS_RELEASE reason=endpoint_recovery_failed"
    return 1
  fi
  log "rollback_verified=true previous_release=$PREVIOUS_RELEASE"
}

finish_deployment() {
  local result=$?
  local ended_utc
  trap - EXIT

  if (( result != 0 && SWITCHED == 1 )); then
    log "deployment_validation_failed=true commit_sha=$RELEASE_SHA previous_release=$PREVIOUS_RELEASE"
    if ! restore_previous_release; then
      log "deployment_result=failed_rollback_failed=true"
    fi
  fi

  if (( STAGING_CREATED == 1 )) && [[ -n "$STAGING_DIR" && "$STAGING_DIR" == "$RELEASES_DIR/.staging-${RELEASE_SHA}-${DEPLOYMENT_BUILD_ID}" && -d "$STAGING_DIR" && ! -L "$STAGING_DIR" ]]; then
    rm -rf -- "$STAGING_DIR"
  fi

  ended_utc=$(date -u '+%Y-%m-%dT%H:%M:%SZ')
  if (( result == 0 && DEPLOYMENT_SUCCEEDED == 1 )); then
    log "deployment_record build_id=$DEPLOYMENT_BUILD_ID commit_sha=$RELEASE_SHA release_version=$RELEASE_VERSION previous_release=$PREVIOUS_RELEASE current_release=releases/$RELEASE_SHA result=success start_utc=$STARTED_UTC end_utc=$ended_utc"
  else
    log "deployment_record build_id=$DEPLOYMENT_BUILD_ID commit_sha=$RELEASE_SHA release_version=$RELEASE_VERSION previous_release=$PREVIOUS_RELEASE current_release=$(readlink "$CURRENT_LINK" 2>/dev/null || echo unknown) result=failed start_utc=$STARTED_UTC end_utc=$ended_utc"
  fi

  if [[ -n "$WORK_DIR" ]]; then
    rm -rf -- "$WORK_DIR"
  fi
  exit "$result"
}

trap finish_deployment EXIT

if [[ ! -L "$CURRENT_LINK" || ! -d "$CURRENT_LINK" ]]; then
  log "deployment_result=failed reason=nginx_current_symlink_not_migrated"
  exit 1
fi

nginx_config=$(nginx -T 2>/dev/null)
if ! grep -Fq "root $CURRENT_LINK;" <<< "$nginx_config"; then
  log "deployment_result=failed reason=nginx_root_not_current_symlink"
  exit 1
fi
unset nginx_config

if ! systemctl is-active --quiet nginx; then
  log "deployment_result=failed reason=nginx_not_active"
  exit 1
fi

PREVIOUS_RELEASE=$(readlink "$CURRENT_LINK")
[[ "$PREVIOUS_RELEASE" == releases/* && "$PREVIOUS_RELEASE" != *"/../"* && "$PREVIOUS_RELEASE" != */.. ]] || {
  log "deployment_result=failed reason=invalid_previous_release_target"
  exit 1
}

RELEASES_ROOT_REAL=$(readlink -f "$RELEASES_DIR")
PREVIOUS_RELEASE_PATH=$(readlink -f "$CURRENT_LINK")
[[ -n "$RELEASES_ROOT_REAL" && -n "$PREVIOUS_RELEASE_PATH" && -d "$PREVIOUS_RELEASE_PATH" && "$PREVIOUS_RELEASE_PATH" == "$RELEASES_ROOT_REAL/"* ]] || {
  log "deployment_result=failed reason=previous_release_outside_releases_root"
  exit 1
}
validate_release_directory "$PREVIOUS_RELEASE_PATH" || {
  log "deployment_result=failed reason=previous_release_invalid"
  exit 1
}

mkdir -p "$RELEASES_DIR"
WORK_DIR=$(mktemp -d /tmp/roomwise-deploy.XXXXXX)
ZIP_PATH="$WORK_DIR/$ZIP_NAME"
CHECKSUM_PATH="$ZIP_PATH.sha256"

IMDS_RESPONSE=$(curl --fail --silent --show-error --max-time 10 \
  -H Metadata:true \
  --get \
  --data-urlencode 'api-version=2018-02-01' \
  --data-urlencode 'resource=https://storage.azure.com/' \
  --data-urlencode "client_id=$VM_IDENTITY_CLIENT_ID" \
  http://169.254.169.254/metadata/identity/oauth2/token)
STORAGE_TOKEN=$(python3 -c 'import json,sys; print(json.load(sys.stdin)["access_token"])' <<< "$IMDS_RESPONSE")
unset IMDS_RESPONSE

blob_url="https://${RELEASE_STORAGE_ACCOUNT}.blob.core.windows.net/${RELEASE_CONTAINER}/${ZIP_NAME}"
checksum_url="${blob_url}.sha256"
blob_date=$(date -u '+%a, %d %b %Y %H:%M:%S GMT')

curl --fail --silent --show-error --retry 3 --max-time 120 \
  -H "Authorization: Bearer $STORAGE_TOKEN" \
  -H "x-ms-date: $blob_date" \
  -H 'x-ms-version: 2023-11-03' \
  "$blob_url" --output "$ZIP_PATH"
curl --fail --silent --show-error --retry 3 --max-time 30 \
  -H "Authorization: Bearer $STORAGE_TOKEN" \
  -H "x-ms-date: $blob_date" \
  -H 'x-ms-version: 2023-11-03' \
  "$checksum_url" --output "$CHECKSUM_PATH"
unset STORAGE_TOKEN

read -r expected_hash checksum_filename < "$CHECKSUM_PATH"
[[ "$expected_hash" =~ ^[0-9a-f]{64}$ && "$checksum_filename" == "$ZIP_NAME" ]] || {
  log "deployment_result=failed reason=invalid_checksum_file"
  exit 1
}
(cd "$WORK_DIR" && sha256sum --check --status "$ZIP_NAME.sha256") || {
  log "deployment_result=failed reason=checksum_mismatch"
  exit 1
}

ACTUAL_ARCHIVE_HASH=$(sha256sum "$ZIP_PATH" | awk '{print $1}')
RELEASE_DIR="$RELEASES_DIR/$RELEASE_SHA"
STAGING_DIR="$RELEASES_DIR/.staging-${RELEASE_SHA}-${DEPLOYMENT_BUILD_ID}"

if [[ -L "$RELEASE_DIR" ]]; then
  log "deployment_result=failed reason=release_directory_is_symlink"
  exit 1
fi

if [[ -e "$RELEASE_DIR" ]]; then
  [[ -f "$RELEASE_DIR/.roomwise-archive-sha256" ]] || {
    log "deployment_result=failed reason=release_directory_exists_without_manifest"
    exit 1
  }
  [[ "$(cat "$RELEASE_DIR/.roomwise-archive-sha256")" == "$ACTUAL_ARCHIVE_HASH" ]] || {
    log "deployment_result=failed reason=existing_release_checksum_mismatch"
    exit 1
  }
else
  [[ ! -e "$STAGING_DIR" ]] || {
    log "deployment_result=failed reason=staging_directory_collision"
    exit 1
  }
  mkdir -m 0755 "$STAGING_DIR"
  STAGING_CREATED=1
  python3 - "$ZIP_PATH" "$STAGING_DIR" "$RELEASE_SHA" <<'PY'
import json
import os
import pathlib
import stat
import sys
import zipfile

archive_path, destination_path, expected_commit = sys.argv[1:]
destination = pathlib.Path(destination_path).resolve()
required = {"index.html", "styles.css", "app.js", "logic.js", "health.json", "version.json"}

with zipfile.ZipFile(archive_path) as archive:
    entries = archive.infolist()
    if len(entries) > 200 or sum(entry.file_size for entry in entries) > 100 * 1024 * 1024:
        raise SystemExit("Release archive exceeds extraction limits.")

    for entry in entries:
        member = pathlib.PurePosixPath(entry.filename)
        mode = entry.external_attr >> 16
        target = (destination / pathlib.Path(*member.parts)).resolve()
        if member.is_absolute() or ".." in member.parts or not target.is_relative_to(destination):
            raise SystemExit("Release archive contains an unsafe path.")
        if stat.S_ISLNK(mode):
            raise SystemExit("Release archive contains a symbolic link.")
    archive.extractall(destination)

missing = required - {path.relative_to(destination).as_posix() for path in destination.rglob("*") if path.is_file()}
if missing:
    raise SystemExit(f"Release is missing required application files: {sorted(missing)}")

with (destination / "version.json").open(encoding="utf-8") as version_file:
    version = json.load(version_file)
if version.get("commit") != expected_commit or not isinstance(version.get("version"), str):
    raise SystemExit("Release version metadata does not match the requested commit.")

with (destination / "health.json").open(encoding="utf-8") as health_file:
    health = json.load(health_file)
if health != {"status": "ok", "application": "RoomWise"}:
    raise SystemExit("Release health metadata is invalid.")
PY
  printf '%s\n' "$ACTUAL_ARCHIVE_HASH" > "$STAGING_DIR/.roomwise-archive-sha256"
  mv "$STAGING_DIR" "$RELEASE_DIR"
fi

chown -R root:www-data "$RELEASE_DIR"
find "$RELEASE_DIR" -type d -exec chmod 0755 {} +
find "$RELEASE_DIR" -type f -exec chmod 0644 {} +

python3 - "$RELEASE_DIR" "$RELEASE_SHA" <<'PY'
import json
import pathlib
import sys

release_dir = pathlib.Path(sys.argv[1])
expected_commit = sys.argv[2]
required = {"index.html", "styles.css", "app.js", "logic.js", "health.json", "version.json"}
missing = sorted(name for name in required if not (release_dir / name).is_file())
if missing:
    raise SystemExit(f"Release is missing required application files: {missing}")

with (release_dir / "version.json").open(encoding="utf-8") as version_file:
    version = json.load(version_file)
if version.get("commit") != expected_commit or not isinstance(version.get("version"), str):
    raise SystemExit("Release version metadata does not match the requested commit.")

with (release_dir / "health.json").open(encoding="utf-8") as health_file:
    health = json.load(health_file)
if health != {"status": "ok", "application": "RoomWise"}:
    raise SystemExit("Release health metadata is invalid.")
PY

RELEASE_VERSION=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1], encoding="utf-8"))["version"])' "$RELEASE_DIR/version.json")
[[ "$RELEASE_VERSION" =~ ^[A-Za-z0-9._+-]+$ ]] || {
  log "deployment_result=failed reason=invalid_release_version"
  exit 1
}
[[ "$(cat "$RELEASE_DIR/.roomwise-archive-sha256")" == "$ACTUAL_ARCHIVE_HASH" ]] || {
  log "deployment_result=failed reason=staged_release_checksum_mismatch"
  exit 1
}
nginx -t

temporary_link="$BASE_DIR/.current-${RELEASE_SHA}-${DEPLOYMENT_BUILD_ID}"
ln -s "releases/$RELEASE_SHA" "$temporary_link"
mv -Tf "$temporary_link" "$CURRENT_LINK"
SWITCHED=1

systemctl reload nginx
systemctl is-active --quiet nginx
curl --fail --silent --show-error --max-time 10 http://127.0.0.1/ >/dev/null
health_response=$(curl --fail --silent --show-error --max-time 10 http://127.0.0.1/health.json)
python3 -c 'import json,sys; d=json.loads(sys.argv[1]); assert d == {"status":"ok","application":"RoomWise"}' "$health_response"
version_response=$(curl --fail --silent --show-error --max-time 10 http://127.0.0.1/version.json)
python3 - "$version_response" "$RELEASE_SHA" "$RELEASE_VERSION" <<'PY'
import json
import sys
version = json.loads(sys.argv[1])
if version.get("commit") != sys.argv[2] or version.get("version") != sys.argv[3]:
    raise SystemExit("Deployed version endpoint does not match the requested release.")
PY

for asset in index.html styles.css app.js logic.js health.json version.json; do
  status=$(curl --silent --show-error --max-time 10 --output /dev/null --write-out '%{http_code}' "http://127.0.0.1/$asset")
  [[ "$status" == 200 ]] || { log "deployment_result=failed reason=asset_check_failed asset=$asset status=$status"; exit 1; }
done

DEPLOYMENT_SUCCEEDED=1
log "deployment_verified=true commit_sha=$RELEASE_SHA release_version=$RELEASE_VERSION archive_sha256=$ACTUAL_ARCHIVE_HASH"