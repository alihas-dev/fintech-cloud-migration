# =============================================================
# FinTech Cloud Migration — GCP Infrastructure
# Terraform: Dataflow, GCS, Compute Engine, VPC
# =============================================================

terraform {
  required_version = ">= 1.5.0"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 5.0"
    }
  }

  backend "gcs" {
    bucket = "fintech-terraform-state-gcp"
    prefix = "terraform/state"
  }
}

provider "google" {
  project = var.gcp_project_id
  region  = var.gcp_region
}

# ─────────────────────────────────────────
# VPC Network
# ─────────────────────────────────────────
resource "google_compute_network" "fintech_vpc" {
  name                    = "${var.project_name}-vpc"
  auto_create_subnetworks = false
}

resource "google_compute_subnetwork" "fintech_subnet" {
  name          = "${var.project_name}-subnet"
  ip_cidr_range = var.subnet_cidr
  region        = var.gcp_region
  network       = google_compute_network.fintech_vpc.id
}

# ─────────────────────────────────────────
# GCS — Object Storage for Analytics
# ─────────────────────────────────────────
resource "google_storage_bucket" "fintech_analytics" {
  name          = "${var.gcp_project_id}-fintech-analytics-${var.environment}"
  location      = var.gcp_region
  force_destroy = false

  versioning {
    enabled = true
  }

  lifecycle_rule {
    condition {
      age = 90
    }
    action {
      type          = "SetStorageClass"
      storage_class = "NEARLINE"
    }
  }

  uniform_bucket_level_access = true
}

# ─────────────────────────────────────────
# Dataflow — Streaming & Batch Pipelines
# ─────────────────────────────────────────
resource "google_project_service" "dataflow_api" {
  service            = "dataflow.googleapis.com"
  disable_on_destroy = false
}

resource "google_service_account" "dataflow_sa" {
  account_id   = "${var.project_name}-dataflow-sa"
  display_name = "FinTech Dataflow Service Account"
}

resource "google_project_iam_member" "dataflow_worker" {
  project = var.gcp_project_id
  role    = "roles/dataflow.worker"
  member  = "serviceAccount:${google_service_account.dataflow_sa.email}"
}

resource "google_project_iam_member" "dataflow_gcs" {
  project = var.gcp_project_id
  role    = "roles/storage.objectAdmin"
  member  = "serviceAccount:${google_service_account.dataflow_sa.email}"
}

# ─────────────────────────────────────────
# Compute Engine — Hybrid Workloads
# ─────────────────────────────────────────
resource "google_compute_instance" "fintech_worker" {
  count        = var.worker_count
  name         = "${var.project_name}-worker-${count.index + 1}"
  machine_type = var.machine_type
  zone         = "${var.gcp_region}-a"

  boot_disk {
    initialize_params {
      image = "debian-cloud/debian-12"
      size  = 50
      type  = "pd-ssd"
    }
  }

  network_interface {
    subnetwork = google_compute_subnetwork.fintech_subnet.id
  }

  service_account {
    email  = google_service_account.dataflow_sa.email
    scopes = ["cloud-platform"]
  }

  metadata = {
    enable-oslogin = "TRUE"
  }

  shielded_instance_config {
    enable_secure_boot          = true
    enable_vtpm                 = true
    enable_integrity_monitoring = true
  }

  labels = {
    environment = var.environment
    project     = var.project_name
    managed_by  = "terraform"
  }
}

# ─────────────────────────────────────────
# Outputs
# ─────────────────────────────────────────
output "gcs_bucket_name" {
  value = google_storage_bucket.fintech_analytics.name
}

output "dataflow_sa_email" {
  value = google_service_account.dataflow_sa.email
}

output "vpc_name" {
  value = google_compute_network.fintech_vpc.name
}
