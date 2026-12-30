#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DASHBOARD_SOURCE="${DASHBOARD_SOURCE:-$ROOT_DIR/ansible/grafana/dashboards/roomwise-sre-dashboard.json}"
DATASOURCE_SOURCE="${DATASOURCE_SOURCE:-$ROOT_DIR/ansible/grafana/provisioning/datasources/prometheus.yml}"
PROVIDER_SOURCE="${PROVIDER_SOURCE:-$ROOT_DIR/ansible/grafana/provisioning/dashboards/dashboards.yml}"
DASHBOARD_DIR="/var/lib/grafana/dashboards/roomwise"
DATASOURCE_DIR="/etc/grafana/provisioning/datasources"
PROVIDER_DIR="/etc/grafana/provisioning/dashboards"
GRAFANA_URL="${GRAFANA_URL:-http://127.0.0.1:3000}"

for file_path in "$DASHBOARD_SOURCE" "$DATASOURCE_SOURCE" "$PROVIDER_SOURCE"; do
  [[ -r "$file_path" ]] || { echo "FAIL: Required Grafana provisioning file is missing: $file_path" >&2; exit 1; }
done

if [[ "$EUID" -ne 0 ]] && ! command -v sudo >/dev/null 2>&1; then
  echo "FAIL: Grafana deployment requires root privileges." >&2
  exit 1
fi
run_root() {
  if [[ "$EUID" -eq 0 ]]; then
    "$@"
  else
    sudo "$@"
  fi
}

if ! systemctl is-active --quiet grafana-server; then
  echo "FAIL: Grafana is not running." >&2
  exit 1
fi
curl --fail --silent --show-error --max-time 10 "$GRAFANA_URL/api/health" >/dev/null || {
  echo "FAIL: Grafana health endpoint is unavailable." >&2
  exit 1
}

python3 - "$DASHBOARD_SOURCE" <<'PY'
import json
import sys
from pathlib import Path

path = Path(sys.argv[1])
dashboard = json.loads(path.read_text(encoding="utf-8"))
assert dashboard.get("uid") == "roomwise-sre", "Dashboard UID must be roomwise-sre"
assert isinstance(dashboard.get("title"), str) and dashboard["title"], "Dashboard title is required"
assert isinstance(dashboard.get("panels"), list), "Dashboard panels must be a list"
print("PASS: Dashboard JSON and UID are valid.")
PY

dashboard_changed=0
provisioning_changed=0
run_root install -d -m 0755 -o grafana -g grafana "$DASHBOARD_DIR"
run_root install -d -m 0755 -o root -g grafana "$DATASOURCE_DIR"
run_root install -d -m 0755 -o root -g grafana "$PROVIDER_DIR"

if ! cmp --silent "$DASHBOARD_SOURCE" "$DASHBOARD_DIR/roomwise-sre-dashboard.json" 2>/dev/null; then
  run_root install -m 0644 -o grafana -g grafana "$DASHBOARD_SOURCE" "$DASHBOARD_DIR/roomwise-sre-dashboard.json"
  dashboard_changed=1
fi
if ! cmp --silent "$DATASOURCE_SOURCE" "$DATASOURCE_DIR/prometheus.yml" 2>/dev/null; then
  run_root install -m 0644 -o root -g grafana "$DATASOURCE_SOURCE" "$DATASOURCE_DIR/prometheus.yml"
  provisioning_changed=1
fi
if ! cmp --silent "$PROVIDER_SOURCE" "$PROVIDER_DIR/roomwise-dashboards.yml" 2>/dev/null; then
  run_root install -m 0644 -o root -g grafana "$PROVIDER_SOURCE" "$PROVIDER_DIR/roomwise-dashboards.yml"
  provisioning_changed=1
fi

if [[ "$provisioning_changed" -eq 1 ]]; then
  echo "Grafana provisioning files changed; restarting Grafana."
  run_root systemctl restart grafana-server
  for _ in {1..30}; do
    if curl --fail --silent --max-time 2 "$GRAFANA_URL/api/health" >/dev/null; then
      break
    fi
    sleep 1
  done
elif [[ "$dashboard_changed" -eq 1 ]]; then
  echo "Dashboard JSON changed; Grafana file provisioning will detect it automatically."
fi

curl --fail --silent --show-error --max-time 10 "$GRAFANA_URL/api/health" >/dev/null || {
  echo "FAIL: Grafana did not return healthy after provisioning." >&2
  exit 1
}

auth_args=()
if [[ -n "${GRAFANA_ADMIN_USER:-}" && -n "${GRAFANA_ADMIN_PASSWORD:-}" ]]; then
  auth_args=(--user "${GRAFANA_ADMIN_USER}:${GRAFANA_ADMIN_PASSWORD}")
fi

datasource_response=$(curl --fail --silent --show-error --max-time 10 "${auth_args[@]}" "$GRAFANA_URL/api/datasources/uid/prometheus" 2>/dev/null || true)
if [[ -z "$datasource_response" ]]; then
  echo "FAIL: Prometheus data source is not accessible through Grafana API." >&2
  exit 1
fi
if ! printf '%s' "$datasource_response" | python3 -c 'import json,sys; d=json.load(sys.stdin); assert d.get("uid")=="prometheus" and d.get("name")=="Prometheus"' ; then
  echo "FAIL: Prometheus data source UID or name is incorrect." >&2
  exit 1
fi
if [[ -n "${GRAFANA_ADMIN_USER:-}" && -n "${GRAFANA_ADMIN_PASSWORD:-}" ]]; then
  datasource_health=$(curl --fail --silent --show-error --max-time 10 "${auth_args[@]}" "$GRAFANA_URL/api/datasources/uid/prometheus/health" 2>/dev/null || true)
  if [[ -z "$datasource_health" ]] || ! printf '%s' "$datasource_health" | python3 -c 'import json,sys; d=json.load(sys.stdin); assert d.get("status")=="OK"' ; then
    echo "FAIL: Prometheus Grafana data source health check failed." >&2
    exit 1
  fi
else
  curl --fail --silent --show-error --max-time 10 http://127.0.0.1:9090/-/ready >/dev/null || {
    echo "FAIL: Prometheus is not ready for the provisioned Grafana data source." >&2
    exit 1
  }
fi

dashboard_response=""
for _ in {1..30}; do
  dashboard_response=$(curl --fail --silent --show-error --max-time 10 "${auth_args[@]}" "$GRAFANA_URL/api/search?uid=roomwise-sre" 2>/dev/null || true)
  if [[ -n "$dashboard_response" ]] && printf '%s' "$dashboard_response" | python3 -c 'import json,sys; d=json.load(sys.stdin); assert any(x.get("uid")== "roomwise-sre" for x in d)' >/dev/null 2>&1; then
    break
  fi
  sleep 1
done
if [[ -z "$dashboard_response" ]] || ! printf '%s' "$dashboard_response" | python3 -c 'import json,sys; d=json.load(sys.stdin); assert any(x.get("uid")== "roomwise-sre" for x in d)' ; then
  echo "FAIL: RoomWise dashboard was not loaded by Grafana provisioning." >&2
  exit 1
fi

dashboard_title=$(python3 - "$DASHBOARD_SOURCE" <<'PY'
import json
import sys
print(json.load(open(sys.argv[1], encoding="utf-8"))["title"])
PY
)
echo "PASS: Dashboard deployed."
echo "UID: roomwise-sre"
echo "Title: $dashboard_title"
