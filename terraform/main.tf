terraform {
  required_version = ">= 1.5"
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 8.12"
    }
  }

  # Remote backend configured at init time via -backend-config flags
  backend "gcs" {}
}

provider "google" {
  project = var.project_id
  region  = var.region
}

resource "google_storage_bucket" "app_bucket" {
  # Bucket names must be globally unique across GCP
  name     = "${var.project_id}-${var.environment}-${var.region}-data"
  location = var.region

  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = var.force_destroy

  labels = {
    environment = var.environment
    managed_by  = "terraform"
  }
}

output "bucket_name" {
  value = google_storage_bucket.app_bucket.name
}