# ------------------------------------------------------------------------------
# Regional Internal Application Load Balancer (INTERNAL_MANAGED)
# ------------------------------------------------------------------------------

resource "google_compute_region_ssl_policy" "ilb_ssl_policy" {
  name            = "${local.name_prefix}-ilb-ssl-policy"
  region          = var.region
  profile         = "MODERN"
  min_tls_version = "TLS_1_2"
}

resource "google_compute_region_health_check" "ilb_hc" {
  name   = "${local.name_prefix}-ilb-hc"
  region = var.region

  check_interval_sec  = 10
  timeout_sec         = 5
  healthy_threshold   = 2
  unhealthy_threshold = 3

  http_health_check {
    port         = var.health_check_port
    request_path = var.health_check_path
  }
}

resource "google_compute_region_backend_service" "ilb_backend" {
  name                  = "${local.name_prefix}-ilb-backend"
  region                = var.region
  load_balancing_scheme = "INTERNAL_MANAGED"
  protocol              = var.backend_protocol
  port_name             = var.backend_port_name
  timeout_sec           = 30
  health_checks         = [google_compute_region_health_check.ilb_hc.id]

  # Attach an existing Instance Group or NEG when provided
  dynamic "backend" {
    for_each = var.backend_group != "" ? [var.backend_group] : []
    content {
      group           = backend.value
      balancing_mode  = "UTILIZATION"
      capacity_scaler = 1.0
    }
  }
}

resource "google_compute_region_url_map" "ilb_url_map" {
  name            = "${local.name_prefix}-ilb-url-map"
  region          = var.region
  default_service = google_compute_region_backend_service.ilb_backend.id
}

# Note: INTERNAL_MANAGED proxies require certificate_manager_certificates
# (Certificate Maps are only supported on EXTERNAL / EXTERNAL_MANAGED LBs).
resource "google_compute_region_target_https_proxy" "ilb_https_proxy" {
  name       = "${local.name_prefix}-ilb-https-proxy"
  region     = var.region
  url_map    = google_compute_region_url_map.ilb_url_map.id
  ssl_policy = google_compute_region_ssl_policy.ilb_ssl_policy.id

  certificate_manager_certificates = [
    "//certificatemanager.googleapis.com/${google_certificate_manager_certificate.ilb_cert.id}"
  ]
}

resource "google_compute_address" "ilb_ip" {
  name         = "${local.name_prefix}-ilb-ip"
  region       = var.region
  subnetwork   = local.ilb_subnet_id
  address_type = "INTERNAL"
  purpose      = "GCE_ENDPOINT"
}

resource "google_compute_forwarding_rule" "ilb_fr" {
  name                  = "${local.name_prefix}-ilb-fr"
  region                = var.region
  load_balancing_scheme = "INTERNAL_MANAGED"
  ip_protocol           = "TCP"
  port_range            = "443"
  network               = local.network_id
  subnetwork            = local.ilb_subnet_id
  ip_address            = google_compute_address.ilb_ip.id
  target                = google_compute_region_target_https_proxy.ilb_https_proxy.id
  allow_global_access   = var.allow_global_access
  labels                = local.labels

  # Ensure proxy-only subnet exists before creating the INTERNAL_MANAGED forwarding rule
  depends_on = [
    google_compute_subnetwork.proxy_only_subnet,
  ]
}
