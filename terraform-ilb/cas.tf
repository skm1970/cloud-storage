# ------------------------------------------------------------------------------
# Private CA Service (CAS) Pool, Root CA & Certificate Manager Integration
# ------------------------------------------------------------------------------

resource "google_privateca_ca_pool" "ilb_ca_pool" {
  count    = var.create_ca_pool ? 1 : 0
  name     = "${local.name_prefix}-ilb-ca-pool"
  location = var.region
  tier     = var.ca_pool_tier
  labels   = local.labels

  publishing_options {
    publish_ca_cert = true
    publish_crl     = true
  }
}

resource "google_privateca_certificate_authority" "ilb_root_ca" {
  count                    = var.create_ca_pool ? 1 : 0
  location                 = var.region
  pool                     = google_privateca_ca_pool.ilb_ca_pool[0].name
  certificate_authority_id = "${local.name_prefix}-ilb-root-ca"
  type                     = "SELF_SIGNED"
  labels                   = local.labels

  config {
    subject_config {
      subject {
        common_name  = "${var.environment}-${var.region}-internal-root-ca"
        organization = var.ca_organization
      }
    }
    x509_config {
      ca_options {
        is_ca = true
      }
      key_usage {
        base_key_usage {
          cert_sign = true
          crl_sign  = true
        }
        extended_key_usage {
          server_auth = true
        }
      }
    }
  }

  key_spec {
    algorithm = "RSA_PKCS1_4096_SHA256"
  }

  deletion_protection                    = var.ca_deletion_protection
  skip_grace_period                      = !var.ca_deletion_protection
  ignore_active_certificates_on_deletion = !var.ca_deletion_protection
}

# Provision the Certificate Manager service identity and authorize it on the CA pool
resource "google_project_service_identity" "cert_manager" {
  provider = google-beta
  project  = var.project_id
  service  = "certificatemanager.googleapis.com"
}

resource "google_privateca_ca_pool_iam_member" "cert_manager_issuer" {
  ca_pool = local.ca_pool_id
  role    = "roles/privateca.certificateManager"
  member  = google_project_service_identity.cert_manager.member
}

# Regional issuance config linking Certificate Manager to the CAS CA pool
resource "google_certificate_manager_certificate_issuance_config" "ilb_issuance_config" {
  name        = "${local.name_prefix}-ilb-issuance-config"
  description = "Regional Certificate Manager issuance config backed by Private CA"
  location    = var.region
  labels      = local.labels

  certificate_authority_config {
    certificate_authority_service_config {
      ca_pool = local.ca_pool_id
    }
  }

  # Valid lifetime range for CAS-backed Certificate Manager certs is 21 to 30 days
  lifetime                   = "2592000s" # 30 days
  rotation_window_percentage = 66
  key_algorithm              = "ECDSA_P256"

  depends_on = [
    google_privateca_certificate_authority.ilb_root_ca,
    google_privateca_ca_pool_iam_member.cert_manager_issuer,
  ]
}

# Google-managed SSL certificate issued from the CAS CA pool
resource "google_certificate_manager_certificate" "ilb_cert" {
  name        = "${local.name_prefix}-ilb-cas-cert"
  description = "Google-managed CAS SSL certificate for ${var.domain_name}"
  location    = var.region
  labels      = local.labels

  managed {
    domains         = [var.domain_name]
    issuance_config = google_certificate_manager_certificate_issuance_config.ilb_issuance_config.id
  }
}
