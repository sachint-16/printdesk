# PrintDesk Azure Infrastructure

This Terraform configuration provisions one Ubuntu Linux VM and its network resources in the existing trainer-assigned Azure resource group. It does not create a resource group, managed identity, role assignment, service principal, storage account, or remote Terraform backend.

## Architecture

The VM has a Standard static public IP and a NIC in a dedicated subnet. The subnet is associated with an NSG that allows inbound SSH (TCP 22) only from `allowed_ssh_cidr` and denies all other inbound traffic. Outbound rules allow required DNS, HTTP, and HTTPS traffic to the Internet, allow virtual-network traffic, and retain a final deny rule for other Internet destinations. Nginx, Grafana, and monitoring ports are not opened publicly. Access to application services uses SSH tunnels.

The VM authenticates with the supplied SSH public key and attaches the existing user-assigned managed identity. Its OS disk is Azure managed storage. All provisioned resources receive `resource_tags`.

## Resources

- Existing resource group lookup (`azurerm_resource_group` data source only)
- Virtual network and subnet
- Network security group and subnet association
- Standard static public IP
- Network interface
- One Ubuntu Linux virtual machine with managed OS disk and existing user-assigned identity

## Prerequisites

- Terraform `>= 1.5.0`
- Azure CLI installed and authenticated with `az login`, or another AzureRM-supported authentication method
- Permission to read the existing resource group and create the listed resources in it
- Trainer-approved values for the subscription, tenant, resource group, region, VM SKU, Ubuntu image, naming, tags, address ranges, and team SSH CIDR
- The existing user-assigned managed identity's full resource ID
- An SSH key pair; provide the path to its public key only

Authentication credentials should be supplied using a supported AzureRM authentication method or environment variables. Do not put client secrets, access keys, or other credentials in `.tfvars` files.

## Trainer-Provided Values

Copy `terraform.tfvars.example` to `terraform.tfvars` and replace every placeholder with the trainer-approved value. Configure:

- `subscription_id` and `tenant_id`
- `resource_group_name` (the existing group) and `location`
- `vm_name` and `vm_size`
- `admin_username` and `ssh_public_key_path`
- `allowed_ssh_cidr` (the approved team public IP/CIDR, never `0.0.0.0/0`)
- `managed_identity_id` (the existing user-assigned identity resource ID)
- `vnet_address_space` and `subnet_address_prefix` (the subnet must fit inside the VNet range)
- `resource_tags` (all tags required by the trainer or Azure policy)
- `ubuntu_image_publisher`, `ubuntu_image_offer`, `ubuntu_image_sku`, and `ubuntu_image_version`

The example file contains placeholders and is not a deployable configuration. `ssh_public_key_path` must point to an existing public key file on the machine running Terraform.

## Initialize and Validate

From this directory:

```sh
cp terraform.tfvars.example terraform.tfvars
# Edit terraform.tfvars with the approved values.
terraform init
terraform fmt -check -recursive
terraform validate
```

`terraform init` downloads the AzureRM provider and creates or updates `.terraform.lock.hcl`. Commit that lock file to preserve the selected provider build. Initialization does not provision Azure resources.

## Review the Plan

```sh
terraform plan -out=printdesk.tfplan
terraform show printdesk.tfplan
```

Check that the plan reads (but does not create, change, or destroy) the existing resource group, creates only the listed network and VM resources, uses the approved region/SKU/image/tags, attaches the supplied existing identity, and allows SSH only from the approved CIDR. Confirm no inbound rules open ports 80, 3000, 9090, 9100, or 9115, and verify outbound rules match trainer policy. Do not proceed if Terraform proposes changes to unrelated or trainer-owned resources.

## Apply

This project setup intentionally stops before applying infrastructure. Apply only after the trainer has reviewed and approved the exact plan:

```sh
terraform apply printdesk.tfplan
```

No `terraform apply` or `terraform destroy` is run as part of this setup.

## Outputs

After an approved apply, inspect the requested values with:

```sh
terraform output
terraform output -raw vm_public_ip
```

Outputs include the VM name and resource ID, public and private IP addresses, existing resource group name, and managed identity resource ID.

## SSH Connectivity

Use the private key corresponding to the configured public key and the approved administrator username:

```sh
ssh -i /path/to/private-key ADMIN_USERNAME@VM_PUBLIC_IP
```

For a service configured to listen on loopback, create a tunnel instead of exposing its port publicly. For example, forward a local port to the VM's loopback listener:

```sh
ssh -i /path/to/private-key -L LOCAL_PORT:127.0.0.1:REMOTE_PORT ADMIN_USERNAME@VM_PUBLIC_IP
```

Replace the example ports and username with the service's actual configuration. Keep the team public IP/CIDR current with the trainer-approved value.

## State Security

No backend is configured because trainer-provided backend details are required. Terraform therefore uses local state by default. Treat state and plan files as sensitive: they can contain infrastructure metadata and must not be committed, shared casually, or stored in an unprotected location. The `.gitignore` excludes local state, plans, real tfvars, and crash logs. Protect local state with appropriate filesystem controls and backups, or use a trainer-approved secure remote backend before team/shared use. Never commit state files or credentials. Keep `.terraform.lock.hcl` under version control.

## Cleanup

Cleanup is not automatic. Only after trainer approval, inspect a destroy plan and ensure it targets only resources managed by this Terraform configuration. The existing resource group is a data source and is not managed or destroyed here. Never delete the trainer-owned resource group or unrelated resources.