# ------------------------------------------------------------------------------
# Private Service Connect (PSC) Service Attachment exposing the ILB
# ------------------------------------------------------------------------------

resource "google_compute_service_attachment" "ilb_psc" {
  name        = "${local.name_prefix}-ilb-psc"
  region      = var.region
  description = "PSC Service Attachment exposing ${local.name_prefix} Internal Application Load Balancer"

  connection_preference = var.psc_connection_preference
  # Must be false for INTERNAL_MANAGED forwarding rules (L7 proxies do not accept raw PROXY protocol headers)
  enable_proxy_protocol = false

  nat_subnets    = [local.psc_nat_subnet_id]
  target_service = google_compute_forwarding_rule.ilb_fr.id
  domain_names   = length(local.normalized_psc_domains) > 0 ? local.normalized_psc_domains : null

  dynamic "consumer_accept_lists" {
    for_each = var.psc_connection_preference == "ACCEPT_MANUAL" ? var.psc_consumer_accept_lists : []
    content {
      project_id_or_num = consumer_accept_lists.value.project_id_or_num
      connection_limit  = consumer_accept_lists.value.connection_limit
    }
  }

  depends_on = [
    google_compute_subnetwork.psc_nat_subnet,
  ]
}
