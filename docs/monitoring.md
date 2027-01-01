# PrintDesk — Monitoring and Observability

## 1. Overview

PrintDesk uses a self-hosted monitoring stack deployed on the Azure Ubuntu virtual machine. The monitoring solution provides application availability, HTTP response time, infrastructure utilization, alerting and deployment correlation.

## 2. Monitoring Components

| Component | Purpose | Port |
|---|---|---|
| Nginx | Hosts the PrintDesk application | 80 |
| Grafana OSS | Monitoring dashboards and visualization | 3000 |
| Prometheus | Metrics collection and alert evaluation | 9090 |
| Node Exporter | VM infrastructure metrics | 9100 |
| Blackbox Exporter | HTTP endpoint monitoring | 9115 |
| Azure Monitor | Azure platform-level metrics | Azure Portal |

All monitoring services listen on loopback interfaces. Remote access is provided through secure SSH port forwarding.

## 3. Monitoring Architecture

- Blackbox Exporter probes the PrintDesk HTTP endpoints.
- Node Exporter collects CPU, memory, filesystem, disk and network metrics.
- Prometheus scrapes metrics every 15 seconds.
- Prometheus evaluates alert rules every 15 seconds.
- Grafana uses Prometheus as its data source.
- Azure Monitor provides independent platform-level visibility.

## 4. Application Endpoints

| Endpoint | Purpose |
|---|---|
| http://127.0.0.1/ | Actual application availability |
| http://127.0.0.1/health.json | Deployed release health |
| http://127.0.0.1/health | Nginx health endpoint |

Six Prometheus scrape targets and three successful HTTP probes were verified during normal operation.

## 5. Grafana Dashboard

Dashboard UID: `printdesk-monitoring`

Dashboard source: `monitoring/dashboards/printdesk-monitoring.json`

The dashboard includes 18 panels covering:

- Application, release and Nginx availability
- HTTP status codes
- HTTP response time and response time history
- 95th percentile response time
- Rolling five-minute availability
- Observed probe count and failed probes
- SLO target and remaining error budget
- CPU, memory and root filesystem utilization
- Infrastructure utilization history
- Active alerts and missing probe detection

## 6. PromQL Queries

### Application Availability

```promql
probe_success{job="printdesk-blackbox",endpoint="application"}
```

### HTTP Status Code

```promql
probe_http_status_code{job="printdesk-blackbox",endpoint="application"}
```

### HTTP Response Time in Milliseconds

```promql
probe_duration_seconds{job="printdesk-blackbox",endpoint="application"} * 1000
```

### P95 Response Time

```promql
(
  1000 * quantile_over_time(
    0.95,
    probe_duration_seconds{job="printdesk-blackbox",endpoint="application"}[5m]
  )
)
and
(
  count_over_time(
    probe_duration_seconds{job="printdesk-blackbox",endpoint="application"}[5m]
  ) >= 10
)
```

### Rolling Five-Minute Availability

```promql
100 * avg_over_time(
  probe_success{job="printdesk-blackbox",endpoint="application"}[5m]
)
```

### CPU Utilization

```promql
100 * (
  1 - avg by(instance)(
    rate(node_cpu_seconds_total{job="node-exporter",mode="idle"}[5m])
  )
)
```

### Memory Utilization

```promql
100 * (
  1 - node_memory_MemAvailable_bytes{job="node-exporter"}
  / node_memory_MemTotal_bytes{job="node-exporter"}
)
```

### Root Filesystem Utilization

```promql
100 * (
  1 - node_filesystem_avail_bytes{job="node-exporter",mountpoint="/"}
  / node_filesystem_size_bytes{job="node-exporter",mountpoint="/"}
)
```

## 7. SLI, SLO and Error Budget

The Service Level Indicator (SLI) is calculated as successful HTTP probes divided by observed HTTP probes.

| Parameter | Value |
|---|---|
| Demonstration SLO | 99% |
| Allowed error budget | 1% |
| Observation window | 5 minutes |
| Scrape interval | 15 seconds |
| Observed probes during verification | 20 |
| Successful probes | 20 |
| Failed probes | 0 |
| Observed availability | 100% |
| Remaining error budget | 100% |

These values represent an observed verification window, not a long-term availability guarantee.

## 8. Alerting

Alert rules are maintained in:

`monitoring/alerts/printdesk-alerts.yml`

| Alert | Condition | Duration | Severity |
|---|---|---|---|
| PrintDeskApplicationDown | Application probe fails | 1 minute | Critical |
| PrintDeskHighLatency | Successful HTTP probe exceeds 500 ms | 2 minutes | Warning |
| PrintDeskProbeMissing | No application probe samples | 45-second observation window | Critical |

All three alert rules were successfully loaded and evaluated by Prometheus.

Controlled outage testing and alert state transition verification are tracked separately as part of the resilience exercise.

External notification delivery has not yet been verified.

## 9. Azure Monitor Cross-Check

The following Azure VM platform metrics were reviewed alongside corresponding Node Exporter metrics:

| Azure Metric | Aggregation |
|---|---|
| Percentage CPU | Average |
| OS Disk Read Bytes/sec | Average |
| OS Disk Write Bytes/sec | Average |
| Network In Total | Sum |
| Network Out Total | Sum |

Azure platform metrics and guest operating system metrics may differ because of sampling intervals, measurement boundaries and aggregation methods.

The comparison is intended to establish consistent operational trends rather than exact numerical equality.

## 10. Nginx Log Monitoring

Application access and error logs are available at:

```text
/var/log/nginx/printdesk.access.log
/var/log/nginx/printdesk.error.log
```

Useful troubleshooting commands:

```bash
sudo tail -n 20 /var/log/nginx/printdesk.access.log
sudo tail -n 20 /var/log/nginx/printdesk.error.log
systemctl status nginx --no-pager
```

HTTP requests and service logs were reviewed during monitoring verification.

## 11. Deployment Correlation

### V1 Release

| Property | Value |
|---|---|
| Release version | 1.0.0 |
| Build ID | 53050476076 |
| Commit SHA | 22819a15c4d96cb2d1ff9494023796a6ebcdf99b |
| Deployment timestamp | 2026-12-31T22:45:44Z |
| Deployment status | Succeeded |

A V1 deployment verification annotation was added to Grafana.

The annotation records post-deployment verification rather than the original deployment timestamp. Historical application probe data was unavailable for the original deployment window because the updated monitoring configuration was introduced later.

V2 deployment annotations and before-and-after metric comparisons will be recorded during the V2 release.

## 12. Ansible Automation

Monitoring configuration is maintained through:

- `ansible/playbooks/configure-vm.yml`
- `ansible/playbooks/configure-monitoring.yml`
- `ansible/roles/prometheus/tasks/main.yml`
- `ansible/roles/prometheus/templates/prometheus.yml.j2`
- `ansible/roles/prometheus/handlers/main.yml`

Run the dedicated monitoring playbook:

```bash
cd ansible
ansible-playbook playbooks/configure-monitoring.yml
```

The dedicated monitoring playbook validates configuration files, installs alert rules, applies configuration changes and verifies monitoring targets and alert evaluation health.

Repeated execution was verified with zero configuration changes and zero failures, demonstrating idempotency.

The updated original Prometheus role requires additional runtime validation.

## 13. Secure Monitoring Access

Monitoring ports are not exposed publicly.

Example SSH tunnel:

```bash
ssh -N -o ExitOnForwardFailure=yes \
  -i ~/.ssh/printdesk_key \
  -L 127.0.0.1:8081:127.0.0.1:80 \
  -L 127.0.0.1:3001:127.0.0.1:3000 \
  -L 127.0.0.1:9091:127.0.0.1:9090 \
  azureuser@VM_PUBLIC_IP
```

| Service | Local URL |
|---|---|
| PrintDesk | http://127.0.0.1:8081 |
| Grafana | http://127.0.0.1:3001 |
| Prometheus | http://127.0.0.1:9091 |

Credentials and private SSH keys must not be committed to GitHub.

## 14. Monitoring Limitations

- Local HTTP probes do not represent internet-wide application availability.
- A complete VM outage also stops the co-located monitoring services.
- Azure Monitor provides independent platform-level visibility.
- Browser localStorage print jobs are not server-side transactions.
- HTTP request counts must not be interpreted as print job counts.
- Missing probe data must be distinguished from application failure.
- Dashboard JSON exports do not include individual annotation events stored in Grafana's database.

## 15. Verification Summary

| Verification | Status |
|---|---|
| Monitoring services running | Passed |
| Six Prometheus targets healthy | Passed |
| Three HTTP probes successful | Passed |
| Grafana dashboard configured | Passed |
| SLI/SLO calculation | Passed |
| Alert rule evaluation | Passed |
| V1 verification annotation | Completed |
| Azure Monitor cross-check | Completed |
| Nginx log review | Completed |
| Dedicated monitoring playbook idempotency | Passed |
| Updated original role runtime validation | Pending |
| Controlled outage and alert recovery | Pending |
| V2 deployment correlation | Pending |
| Rollback rehearsal | Pending |