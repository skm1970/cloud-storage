terraform {
  required_version = ">= 1.5"
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 8.12"
    }
    google-beta = {
      source  = "hashicorp/google-beta"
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

provider "google-beta" {
  project = var.project_id
  region  = var.region
}

locals {
  name_prefix = "${var.environment}-${var.region}"
  labels = {
    environment = var.environment
    managed_by  = "terraform"
    component   = "internal-alb"
  }

  network_id           = var.create_network ? google_compute_network.ilb_vpc[0].id : data.google_compute_network.existing[0].id
  network_name         = var.create_network ? google_compute_network.ilb_vpc[0].name : data.google_compute_network.existing[0].name
  ilb_subnet_id        = var.create_network ? google_compute_subnetwork.ilb_subnet[0].id : data.google_compute_subnetwork.existing_ilb[0].id
  proxy_only_subnet_id = var.create_network ? google_compute_subnetwork.proxy_only_subnet[0].id : data.google_compute_subnetwork.existing_proxy_only[0].id
  psc_nat_subnet_id    = var.create_network ? google_compute_subnetwork.psc_nat_subnet[0].id : data.google_compute_subnetwork.existing_psc_nat[0].id

  ca_pool_id = var.create_ca_pool ? google_privateca_ca_pool.ilb_ca_pool[0].id : var.existing_ca_pool_id

  normalized_psc_domains = [
    for d in var.psc_domain_names : endswith(d, ".") ? d : "${d}."
  ]
}
