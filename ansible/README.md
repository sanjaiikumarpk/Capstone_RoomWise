# RoomWise Ansible Configuration

## Architecture

The control node is this Linux workstation. The managed node is `sanjaipk-roomwise-bs09-vm` at `20.207.194.157`, managed as `azureuser` using `~/.ssh/RoomWise`.

RoomWise is a static browser application. It uses browser `localStorage` and does not require Node.js, Python application code, a database, or a backend runtime. The playbook installs Nginx and deploys the existing `site/` directory to `/var/www/roomwise`.

## Files

- `ansible.cfg`: local Ansible defaults
- `inventory.ini`: Azure VM inventory
- `roomwise-nginx.conf.j2`: Nginx virtual host template
- `site.yml`: repeatable host configuration and deployment playbook

## Validation

Run from the repository root:

```bash
cd ansible
ansible-inventory --graph
ansible-inventory --list
ansible roomwise-vm -m ping
ansible-playbook --syntax-check site.yml
```

Verified results:

- Inventory graph resolved `roomwise-vm` under `@roomwise`.
- Ansible ping returned `SUCCESS` with `ping: pong`.
- Playbook syntax validation passed.
- First playbook run: `ok=10`, `changed=8`, `failed=0`.
- Nginx reported `active` through `systemctl is-active nginx`.
- Loopback health request returned HTTP 200 with `{"status":"ok","application":"RoomWise"}`.
- Second playbook run: `ok=9`, `changed=0`, `failed=0`, confirming idempotency.
- The local unit test suite passed all 7 tests.

## Deployment

Run only after trainer approval and successful review:

```bash
cd ansible
ansible-playbook site.yml
```

## Repeatability

Run the playbook a second time and verify that it reports no unexpected changed tasks:

```bash
ansible-playbook site.yml
```

## Health Check

The VM NSG currently permits SSH only from `103.178.166.152/32`; HTTP is not publicly exposed. From the VM or through an approved SSH tunnel:

```bash
curl --fail --silent http://127.0.0.1/health.json
```

The SSH private key is never stored in this repository.

## Monitoring setup

Run these commands only from the control workstation after trainer approval:

```bash
# Validate the existing inventory and monitoring playbook
ansible-playbook -i ansible/inventory.ini ansible/site.yml --syntax-check
ansible-playbook -i ansible/inventory.ini ansible/monitoring.yml --syntax-check

# Preview changes without applying them
ansible-playbook -i ansible/inventory.ini ansible/monitoring.yml --check --diff

# Reproducible setup wrapper
./scripts/setup-roomwise-monitoring.sh
./scripts/setup-roomwise-monitoring.sh --check

# Deploy the file-provisioned Grafana dashboard
./scripts/deploy-grafana-dashboard.sh

# Validate loopback services and monitoring health
./scripts/validate-roomwise-monitoring.sh

# Validate deployment metric serialization without publishing to a VM
./tests/publish-roomwise-deployment-metric.test.sh
```

The setup script does not add Azure identities, role assignments, NSG rules, or public monitoring endpoints. Monitoring services are configured for loopback access only.
