# RoomWise Azure Phase 2 Architecture

```mermaid
flowchart TB
  user[Approved Team Public IP<br/>103.178.166.152/32]
  ssh[SSH TCP 22]
  gh[Future GitHub Actions OIDC]
  rg[(Existing RG-Birlasoft09)]

  subgraph net[RoomWise Azure Network]
    vnet[VNet<br/>10.10.0.0/16]
    subnet[Subnet<br/>10.10.1.0/24]
    nsg[NSG<br/>SSH 22 allow approved CIDR only]
    pip[Standard Static Public IP]
    nic[Network Interface]
  end

  subgraph vmhost[Ubuntu 22.04 LTS VM]
    vm[roomwise VM<br/>sanjaipk-roomwise-bs09-vm]
    disk[Managed OS Disk<br/>sanjaipk-roomwise-bs09-osdisk]
    identity[Existing Trainer User-Assigned Managed Identity]
    nginx[Nginx<br/>Loopback only in later phase]
    grafana[Grafana OSS<br/>Loopback only]
    prometheus[Prometheus<br/>Loopback only]
    node[Node Exporter<br/>Loopback only]
    blackbox[Blackbox Exporter<br/>Loopback only]
  end

  rg --> vnet
  vnet --> subnet
  subnet --> nsg
  nsg --> nic
  pip --> nic
  nic --> vm
  vm --> disk
  identity -. attached when approved .-> vm
  vm --> nginx
  vm --> grafana
  vm --> prometheus
  vm --> node
  vm --> blackbox

  user -->|Approved public SSH| ssh --> pip
  ssh -. future SSH tunnel .-> nginx
  ssh -. future SSH tunnel .-> grafana
  gh -. future Run Command and artifact deployment .-> vm
```

## Traffic Boundaries

- Public traffic is limited to SSH on TCP 22 from `103.178.166.152/32` until the trainer approves another CIDR.
- The static public IP belongs to the VM NIC and is not a public service endpoint for Nginx or monitoring.
- Nginx, Grafana, Prometheus, Node Exporter, and Blackbox Exporter remain loopback-only targets for later configuration phases.
- GitHub Actions access is not configured in Phase 2; it will use approved OIDC and authorized Run Command paths later.
- No storage account, role assignment, federated credential, service principal, or new managed identity is created by this Terraform configuration.
