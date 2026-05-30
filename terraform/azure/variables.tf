variable "azure_region" {
  description = "Azure Region"
  type        = string
  default     = "eastus"
}

variable "environment" {
  type    = string
  default = "prod"
}

variable "project_name" {
  type    = string
  default = "fintech"
}

variable "k8s_version" {
  type    = string
  default = "1.29"
}

variable "vnet_cidr" {
  type    = string
  default = "10.1.0.0/16"
}

variable "aks_subnet_cidr" {
  type    = string
  default = "10.1.1.0/24"
}

variable "synapse_admin_user" {
  description = "Synapse SQL admin username"
  type        = string
  sensitive   = true
}

variable "synapse_admin_password" {
  description = "Synapse SQL admin password"
  type        = string
  sensitive   = true
}
