# PrintDesk Deployment Runbook

## Before Deployment

- Azure permissions are explicitly approved.
- `AZURE_DEPLOY_ENABLED=true` is set only for the approved repository environment.
- `AZURE_RESOURCE_GROUP`, `AZURE_VM_NAME`, `AZURE_STORAGE_ACCOUNT`, `AZURE_STORAGE_CONTAINER`, and `AZURE_VM_MANAGED_IDENTITY_CLIENT_ID` are configured.
- Azure OIDC secrets are valid and the federated subject matches `main`.
- The live VM is reachable through Azure Run Command.
- The private Blob container exists.

Do not enable deployment until those prerequisites are confirmed.

## Deployment Process

The CD workflow only deploys a successfully packaged artifact. It:

1. Downloads the CI artifact.
2. Verifies the ZIP SHA-256 checksum locally.
3. Logs in with Azure OIDC.
4. Uploads the ZIP, checksum, and deployment scripts to private Blob Storage.
5. Executes `deploy.sh` on the existing VM through Azure Run Command.
6. Requires an explicit remote success marker and a successful remote exit status.

The VM uses its own managed identity to download private artifacts.

## Release Layout

- `/var/www/printdesk-releases/<release>`: immutable staged release
- `/var/www/printdesk`: symlink to the active release
- `/var/www/printdesk-metadata/deployments.log`: deployment metadata
- `/var/www/.printdesk-deploy.lock`: cross-process deployment lock

Nginx remains rooted at `/var/www/printdesk`; activating a release replaces the symlink target.

## Deployment Metadata

Each deployment that reaches the live verification stage records:

- UTC start/completion timestamps
- Build/run ID
- Commit SHA
- Release version
- Expected checksum
- Previous release
- Current release
- Status
- Rollback result
- Rollback reason

Attempts rejected before release staging or switching (for example, an invalid checksum or unsafe archive) exit without a deployment-log entry; use the workflow output for those failures.

## Rollback

Post-switch HTTP verification failures automatically restore the previous release symlink. A first deployment restores the preserved original directory when verification fails.

For manual rollback, run the rollback script only with an approved previous release directory:

```sh
sudo scripts/deployment/rollback.sh /var/www/printdesk /var/www/printdesk-releases/PREVIOUS_RELEASE
```

## Remote Verification

Check the VM without exposing application ports publicly:

```sh
curl --fail http://127.0.0.1/health.json
curl --fail http://127.0.0.1/version.json
sudo ss -lntp | grep -E ':(80|3000|9090|9100|9115)'
sudo tail -n 20 /var/www/printdesk-metadata/deployments.log
```

Use SSH tunnels for application and Grafana access.

## Troubleshooting

- Azure login failures: verify the subject, tenant, client ID, subscription, and federated credential.
- No subscriptions: stop and verify Azure RBAC; do not bypass permissions.
- Blob upload failure: verify OIDC data-plane permissions and private container configuration.
- Run Command failure: inspect workflow output and the remote script exit code, not only the Azure API status.
- Rollback failure: preserve the deployment log and release directories, then coordinate with the trainer before manual changes.

## Security

Do not use SAS tokens, account keys, passwords, or client secrets. Do not expose application or monitoring ports. Do not modify Azure NSG rules or Terraform resources during CD recovery.
