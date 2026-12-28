variable "resource_group_name" {
  description = "Existing trainer-assigned Azure Resource Group."
  type        = string
  default     = "RG-Birlasoft09"

  validation {
    condition     = length(trimspace(var.resource_group_name)) > 0
    error_message = "resource_group_name must not be empty."
  }
}

variable "naming_prefix" {
  description = "Resource naming prefix."
  type        = string
  default     = "sanjaipk-roomwise-bs09"

  validation {
    condition     = length(trimspace(var.naming_prefix)) > 0
    error_message = "naming_prefix must not be empty."
  }
}

variable "location" {
  description = "Approved Azure region. Central India is a candidate until trainer approval."
  type        = string
  default     = "centralindia"

  validation {
    condition     = length(trimspace(var.location)) > 0
    error_message = "location must not be empty."
  }
}

variable "vm_size" {
  description = "Requested Azure VM SKU; trainer approval is required before deployment."
  type        = string
  default     = "Standard_B2ats_v2"

  validation {
    condition = (
      var.vm_size == "PENDING_TRAINER_APPROVAL" ||
      can(regex("^Standard_[A-Z0-9][A-Za-z0-9_-]*$", var.vm_size))
    )
    error_message = "vm_size must be PENDING_TRAINER_APPROVAL or a valid Azure VM SKU name."
  }
}

variable "admin_username" {
  description = "Linux administrator username."
  type        = string
  default     = "azureuser"

  validation {
    condition     = length(trimspace(var.admin_username)) > 0
    error_message = "admin_username must not be empty."
  }
}

variable "ssh_public_key_path" {
  description = "Absolute path to the SSH public key used by the Linux VM."
  type        = string
  default     = "/root/.ssh/RoomWise.pub"

  validation {
    condition     = length(trimspace(var.ssh_public_key_path)) > 0
    error_message = "ssh_public_key_path must not be empty."
  }
}

variable "allowed_ssh_cidr" {
  description = "Approved team public IP or CIDR permitted to access SSH."
  type        = string
  default     = "103.178.166.152/32"

  validation {
    condition     = can(cidrhost(var.allowed_ssh_cidr, 0))
    error_message = "allowed_ssh_cidr must be a valid IPv4 CIDR."
  }
}

variable "managed_identity_id" {
  description = "Full resource ID of the existing trainer-provided User-Assigned Managed Identity."
  type        = string

  validation {
    condition = (
      var.managed_identity_id == "PENDING_TRAINER_IDENTITY_RESOURCE_ID" ||
      can(regex("^/subscriptions/[0-9a-fA-F-]+/resourceGroups/.+/providers/Microsoft\\.ManagedIdentity/userAssignedIdentities/.+$", var.managed_identity_id))
    )
    error_message = "managed_identity_id must be PENDING_TRAINER_IDENTITY_RESOURCE_ID or a full Azure User-Assigned Managed Identity resource ID."
  }
}

variable "tags" {
  description = "Tags applied to RoomWise resources."
  type        = map(string)
  default = {
    project     = "roomwise"
    environment = "capstone"
    team        = "birlasoft09"
    owner       = "sanjaipk"
    managed_by  = "terraform"
  }
}
