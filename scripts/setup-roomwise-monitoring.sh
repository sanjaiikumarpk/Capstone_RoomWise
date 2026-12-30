#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
INVENTORY="$ROOT_DIR/ansible/inventory.ini"
PLAYBOOK="$ROOT_DIR/ansible/monitoring.yml"
CHECK_MODE=0

usage() {
  echo "Usage: ./scripts/setup-roomwise-monitoring.sh [--check]"
  echo "  --check  Run syntax validation and Ansible check/dry-run mode."
}

case "${1:-}" in
  "")
    ;;
  --check|--dry-run)
    CHECK_MODE=1
    ;;
  -h|--help)
    usage
    exit 0
    ;;
  *)
    echo "Unknown argument: $1" >&2
    usage >&2
    exit 2
    ;;
esac

if [[ -r /etc/os-release ]]; then
  . /etc/os-release
  if [[ "${ID:-}" != "ubuntu" ]]; then
    echo "FAIL: RoomWise monitoring setup requires Ubuntu." >&2
    exit 1
  fi
  echo "PASS: Ubuntu ${VERSION_ID:-unknown}"
else
  echo "FAIL: Unable to determine the operating system." >&2
  exit 1
fi

for command_name in ansible-playbook python3 ssh; do
  if ! command -v "$command_name" >/dev/null 2>&1; then
    echo "FAIL: Required command is unavailable: $command_name" >&2
    exit 1
  fi
done

if [[ ! -r "$INVENTORY" || ! -r "$PLAYBOOK" ]]; then
  echo "FAIL: Inventory or monitoring playbook is unavailable." >&2
  exit 1
fi

if [[ "$EUID" -ne 0 ]]; then
  if command -v sudo >/dev/null 2>&1; then
    if ! sudo -n true 2>/dev/null; then
      echo "INFO: Ansible will require sudo privileges on the managed VM."
    fi
  else
    echo "FAIL: sudo is unavailable and the setup script is not running as root." >&2
    exit 1
  fi
fi

echo "PASS: Required dependencies are available."
echo "Running monitoring playbook syntax validation..."
ansible-playbook -i "$INVENTORY" "$PLAYBOOK" --syntax-check
ansible-playbook -i "$INVENTORY" "$ROOT_DIR/ansible/site.yml" --syntax-check

if [[ "$CHECK_MODE" -eq 1 ]]; then
  echo "Running monitoring setup check/dry-run..."
  ansible-playbook -i "$INVENTORY" "$PLAYBOOK" --check --diff
  echo "PASS: Monitoring setup check completed."
else
  echo "Running monitoring playbook..."
  ansible-playbook -i "$INVENTORY" "$PLAYBOOK"
  echo "PASS: Monitoring setup completed. Run the dashboard deployment and validation scripts on/for the VM."
fi
