
#!/usr/bin/env bash
set -uo pipefail

GRAFANA_URL="${GRAFANA_URL:-http://127.0.0.1:3000}"
PROMETHEUS_URL="${PROMETHEUS_URL:-http://127.0.0.1:9090}"
BLACKBOX_URL="${BLACKBOX_URL:-http://127.0.0.1:9115}"
NODE_EXPORTER_URL="${NODE_EXPORTER_URL:-http://127.0.0.1:9100}"

DATASOURCE_CONFIG="/etc/grafana/provisioning/datasources/prometheus.yml"
DASHBOARD_FILE="/var/lib/grafana/dashboards/roomwise/roomwise-sre-dashboard.json"

CRITICAL_FAILURES=0

pass() {
  printf 'PASS: %s\n' "$1"
}

fail() {
  printf 'FAIL: %s\n' "$1" >&2
  CRITICAL_FAILURES=$((CRITICAL_FAILURES + 1))
}

warn() {
  printf 'WARN: %s\n' "$1"
}

# --------------------------------------------------
# 1. Service status
# --------------------------------------------------

for service_name in \
  nginx \
  prometheus \
  prometheus-node-exporter \
  prometheus-blackbox-exporter \
  grafana-server
do
  if systemctl is-active --quiet "$service_name"; then
    pass "Service $service_name is active."
  else
    fail "Service $service_name is not active."
  fi
done

# --------------------------------------------------
# 2. Nginx health endpoint
# --------------------------------------------------

if curl --fail --silent --show-error --max-time 10 \
  http://127.0.0.1/health.json >/dev/null; then
  pass "Nginx health endpoint is available."
else
  fail "Nginx health endpoint is unavailable."
fi

# --------------------------------------------------
# 3. Loopback-only monitoring ports
# --------------------------------------------------

for binding in \
  "127.0.0.1:9090" \
  "127.0.0.1:9100" \
  "127.0.0.1:9115" \
  "127.0.0.1:3000"
do
  if ss -ltn 2>/dev/null |
    awk '{print $4}' |
    grep -Fqx "$binding"; then
    pass "Loopback port is listening: $binding"
  else
    fail "Expected loopback port is not listening: $binding"
  fi
done

# --------------------------------------------------
# 4. Prometheus configuration
# --------------------------------------------------

if command -v promtool >/dev/null 2>&1; then
  if promtool check config /etc/prometheus/prometheus.yml \
    >/dev/null 2>&1; then
    pass "Prometheus configuration is valid."
  else
    fail "Prometheus configuration is invalid."
  fi
else
  fail "promtool is unavailable."
fi

# --------------------------------------------------
# 5. Prometheus readiness
# --------------------------------------------------

if curl --fail --silent --show-error --max-time 10 \
  "$PROMETHEUS_URL/-/ready" >/dev/null; then
  pass "Prometheus is ready."
else
  fail "Prometheus is not ready."
fi

# --------------------------------------------------
# 6. Prometheus scrape targets
# --------------------------------------------------

targets=$(curl --fail --silent --show-error --max-time 10 \
  "$PROMETHEUS_URL/api/v1/targets" 2>/dev/null || true)

if [[ -n "$targets" ]] &&
  printf '%s' "$targets" |
    python3 -c '
import json,sys
d=json.load(sys.stdin)
assert d["status"] == "success"
assert len(d["data"]["activeTargets"]) > 0
' >/dev/null 2>&1; then
  pass "Prometheus reports active scrape targets."
else
  fail "Prometheus reports no usable scrape targets."
fi

# --------------------------------------------------
# 7. Blackbox HTTP probe
# --------------------------------------------------

probe=$(curl --fail --silent --show-error --max-time 15 \
  "$BLACKBOX_URL/probe?module=http_2xx&target=http://127.0.0.1/health.json" \
  2>/dev/null || true)

if [[ -n "$probe" ]] &&
  printf '%s' "$probe" | grep -q '^probe_success 1$'; then
  pass "Blackbox HTTP probe succeeded."
else
  fail "Blackbox HTTP probe did not succeed."
fi

# --------------------------------------------------
# 8. Node Exporter metrics
# --------------------------------------------------

node_metrics=$(curl --fail --silent --show-error --max-time 10 \
  "$NODE_EXPORTER_URL/metrics" 2>/dev/null || true)

if [[ -n "$node_metrics" ]] &&
  printf '%s' "$node_metrics" |
    grep -q '^node_uname_info[{[:space:]]'; then
  pass "Node Exporter metrics are available."
else
  fail "Node Exporter metrics are unavailable."
fi

# --------------------------------------------------
# 9. Grafana health
# --------------------------------------------------

if curl --fail --silent --show-error --max-time 10 \
  "$GRAFANA_URL/api/health" >/dev/null; then
  pass "Grafana health endpoint is available."
else
  fail "Grafana health endpoint is unavailable."
fi

# --------------------------------------------------
# 10. Grafana API authentication
# --------------------------------------------------

auth_args=()

if [[ -n "${GRAFANA_ADMIN_USER:-}" &&
      -n "${GRAFANA_ADMIN_PASSWORD:-}" ]]; then
  auth_args=(--user "${GRAFANA_ADMIN_USER}:${GRAFANA_ADMIN_PASSWORD}")
else
  warn "Grafana admin credentials not supplied; protected API checks may be skipped."
fi

# --------------------------------------------------
# 11. Grafana dashboard validation
# --------------------------------------------------

dashboard=$(curl --fail --silent --show-error --max-time 10 \
  "${auth_args[@]}" \
  "$GRAFANA_URL/api/search?uid=roomwise-sre" \
  2>/dev/null || true)

if [[ -n "$dashboard" ]] &&
  printf '%s' "$dashboard" |
    python3 -c '
import json,sys
d=json.load(sys.stdin)
assert any(x.get("uid") == "roomwise-sre" for x in d)
' >/dev/null 2>&1; then
  pass "Grafana dashboard roomwise-sre is available."
elif [[ -r "$DASHBOARD_FILE" ]]; then
  pass "RoomWise dashboard provisioning file exists."
  warn "Dashboard API verification skipped or unavailable; verify dashboard in Grafana UI."
else
  fail "RoomWise dashboard is unavailable and provisioning file is missing."
fi

# --------------------------------------------------
# 12. Grafana Prometheus datasource validation
# --------------------------------------------------

datasource=$(curl --fail --silent --show-error --max-time 10 \
  "${auth_args[@]}" \
  "$GRAFANA_URL/api/datasources/uid/prometheus" \
  2>/dev/null || true)

if [[ -n "$datasource" ]] &&
  printf '%s' "$datasource" |
    python3 -c '
import json,sys
d=json.load(sys.stdin)
assert d.get("uid") == "prometheus"
' >/dev/null 2>&1; then

  pass "Grafana Prometheus data source exists."

  if [[ -n "${GRAFANA_ADMIN_USER:-}" &&
        -n "${GRAFANA_ADMIN_PASSWORD:-}" ]]; then

    health=$(curl --fail --silent --show-error --max-time 10 \
      "${auth_args[@]}" \
      "$GRAFANA_URL/api/datasources/uid/prometheus/health" \
      2>/dev/null || true)

    if [[ -n "$health" ]] &&
      printf '%s' "$health" |
        python3 -c '
import json,sys
d=json.load(sys.stdin)
assert d.get("status") == "OK"
' >/dev/null 2>&1; then
      pass "Grafana Prometheus data source is healthy."
    else
      fail "Grafana Prometheus data source health check failed."
    fi
  else
    warn "Datasource API health check skipped because Grafana credentials are unavailable."
  fi

elif [[ -r "$DATASOURCE_CONFIG" ]] &&
  grep -qE 'uid:[[:space:]]*prometheus' "$DATASOURCE_CONFIG" &&
  curl --fail --silent --show-error --max-time 10 \
    "$PROMETHEUS_URL/-/ready" >/dev/null; then

  pass "Grafana Prometheus datasource provisioning exists."
  warn "Datasource API verification skipped; confirm datasource connectivity in Grafana UI."

else
  fail "Grafana Prometheus data source is unavailable."
fi

# --------------------------------------------------
# 13. Final result
# --------------------------------------------------

echo
echo "----------------------------------------"

if [[ "$CRITICAL_FAILURES" -eq 0 ]]; then
  echo "RESULT: PASS"
  echo "All critical monitoring checks passed."
  exit 0
fi

echo "RESULT: FAIL ($CRITICAL_FAILURES critical failure(s))"
exit 1
