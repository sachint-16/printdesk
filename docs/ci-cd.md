# PrintDesk CI/CD

## Architecture

The deployment pipeline is `.github/workflows/ci-cd.yml` and has three jobs:

1. `ci-validation` runs Node tests, JavaScript syntax checks, JSON checks, and bounded HTTP smoke tests.
2. `ci-packaging` creates the Version 1.0.0 ZIP and SHA-256 file from `site/` only, stamps build metadata, and uploads one artifact.
3. `cd-deployment` runs only after successful CI, only for pushes to `main`, and only while `AZURE_DEPLOY_ENABLED=true`.

Pull requests run CI only. Pull-request jobs have `contents: read`, never authenticate to Azure, and never request `id-token: write`.
The separate `.github/workflows/validate-azure-access.yml` workflow is manually triggered and accepts execution only from `main`. It validates OIDC, subscription/resource read access, private Blob configuration, Blob upload, VM Run Command, the VM runtime identity's Blob download, and checksum verification. It removes its temporary Blob objects in an `always()` cleanup step and does not deploy the application.

## Triggers

- Pull request targeting `main`
- Push to `main`

CD has GitHub Actions concurrency protection with `cancel-in-progress: false`; VM-side deployment uses a lock directory as a second guard.

## GitHub Secrets

Store these repository or environment secrets:

- `AZURE_CLIENT_ID`
- `AZURE_TENANT_ID`
- `AZURE_SUBSCRIPTION_ID`

The workflow does not print token contents or secret values.

## GitHub Variables

Configure these repository variables:

- `AZURE_DEPLOY_ENABLED=false` while access validation and deployment review are pending
- `AZURE_RESOURCE_GROUP`
- `AZURE_VM_NAME`
- `AZURE_STORAGE_ACCOUNT`
- `AZURE_STORAGE_CONTAINER`
- `AZURE_VM_MANAGED_IDENTITY_CLIENT_ID`

Deployment is disabled until `AZURE_DEPLOY_ENABLED` is exactly `true` on a push to `main`.

## Artifact Contents

The packaging workspace copies `site/` only. `version.json` retains `version` and `commit` plus build fields:

- `buildId`: GitHub run ID
- `buildTimestamp`: UTC build timestamp

The artifact name contains the commit SHA and run ID. The CD job downloads the exact artifact from `ci-packaging` and never rebuilds it.

## Azure CD Preparation

When enabled and permissions are available, the runner:

1. Authenticates with `azure/login@v2` using OIDC.
2. Uploads the ZIP and checksum to private Blob Storage using `--auth-mode login`.
3. Uploads the deployment scripts to the private container.
4. Uses Azure Run Command for the existing VM.

The VM authenticates to storage with its existing managed identity and `--auth-mode login`. The workflow does not use secrets, keys, SAS tokens, or passwords.

## Remote Deployment

The VM downloads the exact ZIP/checksum and all deployment scripts. `deploy.sh` validates the checksum, rejects unsafe archives and any contents other than the six application files, stages a version directory, validates exact version/commit metadata, switches the `/var/www/printdesk` symlink atomically for subsequent releases, verifies loopback endpoints and response metadata, and restores the previous release on post-switch failure.

The Azure Run Command output is inspected for an explicit remote success marker and remote exit status. An Azure API success alone is not considered deployment success.

## Azure Access Readiness

Azure permissions have been provided for this project, but local inspection cannot confirm the live repository configuration or current role assignments. Run the separate access-validation workflow manually from `main` only after reviewing its configured secrets and variables. Keep `AZURE_DEPLOY_ENABLED` false or unset while performing that validation.

The access-validation workflow checks the required existing access:

- Ability for the GitHub identity to run data-plane Blob uploads in the private account.
- Ability for that identity to execute VM Run Commands.
- Ability for the VM identity to download Blob data for its private container.

The deployment identity should have only resource read access, Storage Blob Data Contributor on the target container, and VM Run Command permission. The VM's existing runtime identity should have Storage Blob Data Reader on the target container. Do not create identities or assign roles as part of local validation.

## Enable Deployment Later

1. Confirm Azure RBAC and subscription visibility.
2. Set all required repository variables.
3. Keep secrets and tenant/client data valid.
4. Set `AZURE_DEPLOY_ENABLED=true` in repository variables.
5. Merge an approved push to `main`.
6. Review the workflow output and remote deployment log before treating it as successful.
