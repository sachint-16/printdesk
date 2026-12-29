variable "subscription_id" {
  description = "Trainer-assigned Azure subscription ID."
  type        = string
  sensitive   = true

  validation {
    condition     = can(regex("^[0-9a-fA-F-]{36}$", var.subscription_id))
    error_message = "subscription_id must be a UUID."
  }
}

variable "tenant_id" {
  description = "Azure tenant ID for the trainer-assigned subscription."
  type        = string
  sensitive   = true

  validation {
    condition     = can(regex("^[0-9a-fA-F-]{36}$", var.tenant_id))
    error_message = "tenant_id must be a UUID."
  }
}

variable "resource_group_name" {
  description = "Name of the existing trainer-assigned resource group."
  type        = string

  validation {
    condition     = length(trimspace(var.resource_group_name)) > 0
    error_message = "resource_group_name must not be empty."
  }
}

variable "location" {
  description = "Trainer-approved Azure region for all resources."
  type        = string

  validation {
    condition     = length(trimspace(var.location)) > 0
    error_message = "location must not be empty."
  }
}

variable "vm_name" {
  description = "Trainer-approved name for the team's single virtual machine."
  type        = string

  validation {
    condition     = can(regex("^[A-Za-z0-9][A-Za-z0-9-]{0,51}$", var.vm_name))
    error_message = "vm_name must start with a letter or number and contain at most 52 letters, numbers, or hyphens."
  }
}

variable "vm_size" {
  description = "Trainer-approved Azure VM SKU."
  type        = string

  validation {
    condition     = length(trimspace(var.vm_size)) > 0
    error_message = "vm_size must not be empty."
  }
}

variable "admin_username" {
  description = "Configurable Linux administrator username for SSH key authentication."
  type        = string

  validation {
    condition     = can(regex("^[A-Za-z_][A-Za-z0-9_-]{0,31}$", var.admin_username))
    error_message = "admin_username must be 1-32 characters and use only letters, numbers, underscores, or hyphens."
  }
}

variable "ssh_public_key_path" {
  description = "Absolute local path to the SSH public key approved for this VM."
  type        = string

  validation {
    condition     = length(trimspace(var.ssh_public_key_path)) > 0
    error_message = "ssh_public_key_path must not be empty."
  }
}

variable "allowed_ssh_cidr" {
  description = "Trainer-approved team public IPv4 CIDR allowed to connect to SSH. Must not be open to everyone."
  type        = string

  validation {
    condition = (
      can(cidrhost(var.allowed_ssh_cidr, 0)) &&
      var.allowed_ssh_cidr != "0.0.0.0/0" &&
      var.allowed_ssh_cidr != "::/0"
    )
    error_message = "allowed_ssh_cidr must be a valid CIDR and cannot allow all IPv4 or IPv6 addresses."
  }
}

variable "managed_identity_id" {
  description = "Resource ID of the existing trainer-provided user-assigned managed identity."
  type        = string

  validation {
    condition = can(regex(
      "(?i)^/subscriptions/[^/]+/resourceGroups/[^/]+/providers/Microsoft.ManagedIdentity/userAssignedIdentities/[^/]+$",
      var.managed_identity_id
    ))
    error_message = "managed_identity_id must be the full resource ID of an existing user-assigned managed identity."
  }
}

variable "vnet_address_space" {
  description = "Trainer-approved IPv4 CIDR address space for the virtual network."
  type        = list(string)

  validation {
    condition     = length(var.vnet_address_space) > 0 && alltrue([for cidr in var.vnet_address_space : can(cidrhost(cidr, 0))])
    error_message = "vnet_address_space must contain one or more valid CIDR prefixes."
  }
}

variable "subnet_address_prefix" {
  description = "Trainer-approved subnet IPv4 CIDR contained within vnet_address_space."
  type        = string

  validation {
    condition     = can(cidrhost(var.subnet_address_prefix, 0))
    error_message = "subnet_address_prefix must be a valid CIDR prefix."
  }
}

variable "resource_tags" {
  description = "Trainer-required tags applied to the resources managed by this configuration."
  type        = map(string)

  validation {
    condition     = length(var.resource_tags) > 0
    error_message = "resource_tags must include the trainer-required tags."
  }
}

variable "ubuntu_image_publisher" {
  description = "Publisher of the trainer-approved Ubuntu Marketplace image."
  type        = string
}

variable "ubuntu_image_offer" {
  description = "Offer of the trainer-approved Ubuntu Marketplace image."
  type        = string
}

variable "ubuntu_image_sku" {
  description = "SKU of the trainer-approved Ubuntu Marketplace image."
  type        = string
}

variable "ubuntu_image_version" {
  description = "Version of the trainer-approved Ubuntu Marketplace image, or latest if permitted."
  type        = string
}