output "ilb_ip_address" {
  description = "Internal static IP address of the Regional Internal Application Load Balancer"
  value       = google_compute_address.ilb_ip.address
}

output "forwarding_rule_id" {
  description = "ID of the INTERNAL_MANAGED forwarding rule"
  value       = google_compute_forwarding_rule.ilb_fr.id
}

output "service_attachment_uri" {
  description = "PSC Service Attachment URI consumers use to connect to the ILB"
  value       = google_compute_service_attachment.ilb_psc.self_link
}

output "certificate_id" {
  description = "Resource ID of the Google-managed CAS SSL certificate"
  value       = google_certificate_manager_certificate.ilb_cert.id
}

output "issuance_config_id" {
  description = "Resource ID of the Certificate Manager issuance configuration"
  value       = google_certificate_manager_certificate_issuance_config.ilb_issuance_config.id
}

output "ca_pool_id" {
  description = "Resource ID of the CAS CA pool used to issue certificates"
  value       = local.ca_pool_id
}

output "network_name" {
  description = "VPC network hosting the ILB"
  value       = local.network_name
}

output "proxy_only_subnet_id" {
  description = "Proxy-only subnet ID used by the Regional Internal Application Load Balancer"
  value       = local.proxy_only_subnet_id
}

output "psc_nat_subnet_id" {
  description = "PSC NAT subnet ID used by the Service Attachment"
  value       = local.psc_nat_subnet_id
}
