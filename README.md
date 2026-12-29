# PrintDesk

PrintDesk is a static campus print-job portal configured on an Azure Ubuntu VM. The repository contains the application, Terraform infrastructure, Ansible VM configuration, and a guarded GitHub Actions CI/CD pipeline.

## Repository Layout

- `site/`: PrintDesk static application
- `tests/`: Node.js application tests
- `terraform/`: Azure infrastructure configuration
- `ansible/`: VM configuration roles and runbook
- `.github/workflows/`: OIDC test and CI/CD workflows
- `scripts/ci/`: validation, smoke, and packaging scripts
- `scripts/deployment/`: versioned deployment, verification, and rollback scripts
- `docs/ci-cd.md`: CI/CD architecture and enablement
- `docs/deployment-runbook.md`: operator deployment runbook

## Local Validation

```sh
bash scripts/ci/validate.sh
bash scripts/ci/package.sh dist
bash scripts/tests/test-deployment.sh
```

The deployment fixture uses temporary directories and a temporary HTTP server. It does not modify Azure resources or the live VM.

## CI/CD

Pull requests targeting `main` run tests and packaging-safe validation only. Pushes to `main` run validation and packaging; Azure deployment remains disabled until `AZURE_DEPLOY_ENABLED=true` is set as an approved GitHub repository variable.

No Azure deployment commands execute while deployment is disabled. See [docs/ci-cd.md](docs/ci-cd.md) and [docs/deployment-runbook.md](docs/deployment-runbook.md).
