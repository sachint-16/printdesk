# PrintDesk Ansible Configuration

This directory configures the existing Terraform-provisioned Ubuntu VM. It does not create or modify Azure infrastructure. Nginx, Grafana, Prometheus, Node Exporter, and Blackbox Exporter bind only to loopback; reach them through SSH tunnels. The playbook does not reboot the VM or run `az login`.

The PrintDesk capstone PDF was not present in the workspace during implementation. This setup follows the requirements provided in the project request; compare it with the trainer PDF before deployment if it contains additional constraints.

## Architecture

The `configure-vm.yml` playbook applies reusable roles for common Ubuntu setup, Azure CLI, Nginx, Node Exporter, Blackbox Exporter, Prometheus, and Grafana. Binary releases are pinned and downloaded with SHA-256 verification. Services use native systemd units. Prometheus scrapes itself and both exporters, and asks Blackbox Exporter to probe the local Nginx health endpoint. Grafana provisions Prometheus as its default data source and a file-based dashboard directory.

The local application files are copied from the repository's `site/` directory to `/var/www/printdesk`. Nginx serves them on `127.0.0.1:80` and provides `/health` for monitoring.

## Prerequisites

- Ansible Core 2.15 or later on the control machine
- A reachable existing VM, its approved SSH host key, and the private key corresponding to the VM's authorized public key
- Sudo access for the configured SSH user
- Approved outbound package/release access from the VM, directly or through a trainer-approved proxy
- The existing project `site/` directory

The current Terraform NSG configuration explicitly denies outbound traffic to the `Internet` service tag. Ubuntu APT, Microsoft's Azure CLI repository, Grafana APT, and the Prometheus release archives require outbound access. Do not change Terraform or the NSG for this phase; have the trainer provide an approved egress/proxy path or a sanctioned offline package-delivery method before running the playbook.

## Inventory and SSH Setup

`inventory/hosts.ini` is a machine-local inventory and is excluded from Git. It currently uses the VM address and SSH user/key path found in the existing Terraform state and tfvars. For another control machine, copy `inventory/hosts.ini.example` to `inventory/hosts.ini` and replace its placeholders. The private key itself must remain outside the repository.

Host-key checking is enabled. Before trusting a new host, obtain its SSH host-key fingerprint through an independent trusted channel such as the Azure portal/serial console. Compare it with:

```sh
ssh-keyscan -T 8 -t ed25519 VM_PUBLIC_IP 2>/dev/null | ssh-keygen -lf -
```

Only after verifying the fingerprint, add the host key to the control user's `known_hosts`. Do not disable `host_key_checking` to work around a mismatch. The current host fingerprint still requires out-of-band verification.

The inventory sets the administrator username, private-key path, Python 3 interpreter, and sudo escalation. No SSH password or private-key contents are stored in Ansible files.

## Variables

`group_vars/all.yml` contains the application root, health path, loopback service addresses, data directories, pinned exporter versions/checksums, and expected listener set. `proxy_environment` is empty by default; populate it only with a trainer-approved outbound proxy, without committing credentials. Use Ansible Vault or a protected local vars file if proxy authentication is required.

## Connectivity and Syntax Checks

Run commands from this directory:

```sh
ansible printdesk -m ansible.builtin.ping
ansible-playbook playbooks/configure-vm.yml --syntax-check
```

The ping test requires a verified SSH host key, SSH access, and sudo availability. Syntax checking does not connect to or change the VM.

## Execute the Playbook

After confirming the host key and the approved outbound package path:

```sh
ansible-playbook playbooks/configure-vm.yml
```

For sudo accounts that require a password, use `--ask-become-pass`; do not put the password in inventory or Git. The playbook is designed for repeat execution, does not reboot, and only restarts services when their configuration or binaries change.

## Service Validation

The playbook checks systemd service activity, Azure CLI availability without signing in, the Nginx health response, Grafana's health endpoint and data-source provisioning file, Prometheus readiness, exporter scrape values, Blackbox probe success, and exact loopback listeners with `ss`.

Useful manual checks on the VM:

```sh
systemctl is-active nginx prometheus node-exporter blackbox-exporter grafana-server
az version --output json
curl --fail http://127.0.0.1/health
curl --fail http://127.0.0.1:9090/-/ready
curl --fail 'http://127.0.0.1:9090/api/v1/query?query=up'
curl --fail 'http://127.0.0.1:9090/api/v1/query?query=probe_success%7Bjob%3D%22printdesk-blackbox%22%7D'
curl --fail http://127.0.0.1:3000/api/health
ss -lntp
```

Expected listeners are exactly `127.0.0.1:80`, `127.0.0.1:3000`, `127.0.0.1:9090`, `127.0.0.1:9100`, and `127.0.0.1:9115`. Any wildcard or public binding is a failure.

## SSH Tunnel Access

After successful deployment, forward local ports over SSH. Example for PrintDesk, Grafana, and Prometheus:

```sh
ssh -i /path/to/private-key \
  -L 8080:127.0.0.1:80 \
  -L 3000:127.0.0.1:3000 \
  -L 9090:127.0.0.1:9090 \
  ADMIN_USERNAME@VM_PUBLIC_IP
```

Open `http://127.0.0.1:8080`, `http://127.0.0.1:3000`, or `http://127.0.0.1:9090` locally. Grafana's initial administrator setup must be completed through the tunnel; choose a unique password interactively and never store it in this repository.

## Troubleshooting

- `Host key verification failed`: verify the fingerprint out of band, then update `known_hosts`; do not disable host checking.
- `UNREACHABLE` or SSH timeout: confirm the VM is running, public IP is current, the configured team source CIDR is allowed for SSH, and the key/user are correct.
- APT or release download timeout: the Terraform NSG denies Internet egress. Request the trainer-approved proxy/egress method; do not modify the NSG as part of this phase.
- Sudo failure: confirm the SSH user has authorized sudo access; use `--ask-become-pass` only if required.
- Service failure: inspect `systemctl status SERVICE` and `journalctl -u SERVICE -e`; check that the corresponding port is loopback-only and configuration syntax is valid.
- No Prometheus target data: check exporter service state, `curl` the local exporter endpoint, inspect `/etc/prometheus/prometheus.yml`, and wait for a scrape interval.
- Grafana provisioning not visible: inspect `/etc/grafana/provisioning/datasources/prometheus.yml` and `journalctl -u grafana-server -e`.

## Safe Repeat Execution

Re-running the playbook converges managed files, packages, users, and systemd services. Template or binary changes trigger only the relevant handler. It does not remove unrelated application files, reboot the VM, change Azure resources, open network ports, or perform Azure CLI authentication.

## Deployment Status

Phase 3 deployment completed successfully against `printdesk-vm`. The playbook passed with `ok=62`, `failed=0`, and no unreachable hosts.

Verified live results:

- Nginx, Prometheus, Node Exporter, Blackbox Exporter, and Grafana are active.
- PrintDesk `/health` returns `ok` over `127.0.0.1:80`.
- Prometheus is ready and scrapes Node Exporter and Blackbox Exporter successfully.
- Blackbox Exporter successfully probes the PrintDesk health endpoint.
- Grafana is ready and its Prometheus data source is provisioned at `http://127.0.0.1:9090`.
- `127.0.0.1:80`, `127.0.0.1:3000`, `127.0.0.1:9090`, `127.0.0.1:9100`, and `127.0.0.1:9115` are the only required listeners.
- SSH tunnels passed for PrintDesk, Grafana, and Prometheus.

The temporary tunnel test used local ports `18080`, `13000`, and `19090` and was closed after verification.
