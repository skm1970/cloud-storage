# ------------------------------------------------------------------------------
# VPC Network & Subnets (create new or reference existing)
# ------------------------------------------------------------------------------

data "google_compute_network" "existing" {
  count = var.create_network ? 0 : 1
  name  = var.existing_network_name
}

data "google_compute_subnetwork" "existing_ilb" {
  count  = var.create_network ? 0 : 1
  name   = var.existing_ilb_subnet_name
  region = var.region
}

data "google_compute_subnetwork" "existing_proxy_only" {
  count  = var.create_network ? 0 : 1
  name   = var.existing_proxy_only_subnet_name
  region = var.region
}

data "google_compute_subnetwork" "existing_psc_nat" {
  count  = var.create_network ? 0 : 1
  name   = var.existing_psc_nat_subnet_name
  region = var.region
}

resource "google_compute_network" "ilb_vpc" {
  count                   = var.create_network ? 1 : 0
  name                    = "${local.name_prefix}-ilb-vpc"
  auto_create_subnetworks = false
}

# Standard subnet for the ILB forwarding rule VIP and optional backends
resource "google_compute_subnetwork" "ilb_subnet" {
  count                    = var.create_network ? 1 : 0
  name                     = "${local.name_prefix}-ilb-subnet"
  region                   = var.region
  network                  = google_compute_network.ilb_vpc[0].id
  ip_cidr_range            = var.ilb_subnet_cidr
  private_ip_google_access = true
}

# Dedicated proxy-only subnet required for Regional Internal Application LBs
resource "google_compute_subnetwork" "proxy_only_subnet" {
  count         = var.create_network ? 1 : 0
  name          = "${local.name_prefix}-proxy-only-subnet"
  region        = var.region
  network       = google_compute_network.ilb_vpc[0].id
  ip_cidr_range = var.proxy_only_subnet_cidr
  purpose       = "REGIONAL_MANAGED_PROXY"
  role          = "ACTIVE"
}

# Dedicated NAT subnet required to publish a PSC Service Attachment
resource "google_compute_subnetwork" "psc_nat_subnet" {
  count         = var.create_network ? 1 : 0
  name          = "${local.name_prefix}-psc-nat-subnet"
  region        = var.region
  network       = google_compute_network.ilb_vpc[0].id
  ip_cidr_range = var.psc_nat_subnet_cidr
  purpose       = "PRIVATE_SERVICE_CONNECT"
}

# Allow traffic from the proxy-only subnet and Google health check probes
resource "google_compute_firewall" "allow_ilb_proxy_and_hc" {
  count     = var.create_network ? 1 : 0
  name      = "${local.name_prefix}-allow-ilb-proxy-hc"
  network   = google_compute_network.ilb_vpc[0].id
  direction = "INGRESS"

  source_ranges = [
    var.proxy_only_subnet_cidr,
    "130.211.0.0/22",
    "35.191.0.0/16",
  ]

  target_tags = ["allow-ilb-backend"]

  allow {
    protocol = "tcp"
    ports    = [tostring(var.health_check_port), tostring(var.backend_port)]
  }
}
