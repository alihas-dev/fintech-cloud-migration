variable "gcp_project_id" {
  description = "GCP Project ID"
  type        = string
}

variable "gcp_region" {
  description = "GCP Region"
  type        = string
  default     = "us-central1"
}

variable "environment" {
  type    = string
  default = "prod"
}

variable "project_name" {
  type    = string
  default = "fintech"
}

variable "subnet_cidr" {
  type    = string
  default = "10.2.1.0/24"
}

variable "worker_count" {
  description = "Number of Compute Engine worker instances"
  type        = number
  default     = 2
}

variable "machine_type" {
  description = "GCP machine type for workers"
  type        = string
  default     = "n2-standard-4"
}
