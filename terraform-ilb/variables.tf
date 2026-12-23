variable "project_id" {
  description = "GCP Project ID"
  type        = string
}

variable "region" {
  description = "GCP region for the ILB, CAS pool, certificate, and PSC service attachment"
  type        = string
  validation {
    condition     = contains(["us-central1", "us-east1"], var.region)
    error_message = "Region must be either us-central1 or us-east1."
  }
}

variable "environment" {
  description = "Deployment environment"
  type        = string
  validation {
    condition     = contains(["dev", "test", "prod"], var.environment)
    error_message = "Environment must be one of: dev, test, prod."
  }
}

variable "domain_name" {
  description = "Domain name for the Google-managed CAS SSL certificate (passed from GitHub variable ILB_DOMAIN_NAME)"
  type        = string
  validation {
    condition     = can(regex("^(\\*\\.)?([a-zA-Z0-9-]+\\.)+[a-zA-Z]{2,}$", var.domain_name))
    error_message = "domain_name must be a valid FQDN without protocol or trailing dot (e.g., app.internal.example.com)."
  }
}

# ------------------------------------------------------------------------------
# Networking
# ------------------------------------------------------------------------------

variable "create_network" {
  description = "Set to true to create a new VPC and required subnets; false to reference existing ones"
  type        = bool
  default     = true
}

variable "existing_network_name" {
  description = "Existing VPC network name (used when create_network = false)"
  type        = string
  default     = ""
}

variable "existing_ilb_subnet_name" {
  description = "Existing regular subnet name for ILB VIP (used when create_network = false)"
  type        = string
  default     = ""
}

variable "existing_proxy_only_subnet_name" {
  description = "Existing REGIONAL_MANAGED_PROXY subnet name (used when create_network = false)"
  type        = string
  default     = ""
}

variable "existing_psc_nat_subnet_name" {
  description = "Existing PRIVATE_SERVICE_CONNECT NAT subnet name (used when create_network = false)"
  type        = string
  default     = ""
}

variable "ilb_subnet_cidr" {
  description = "CIDR range for the standard ILB subnet"
  type        = string
  default     = "10.10.0.0/24"
}

variable "proxy_only_subnet_cidr" {
  description = "CIDR range for the proxy-only subnet (minimum /23 recommended)"
  type        = string
  default     = "10.11.0.0/23"
}

variable "psc_nat_subnet_cidr" {
  description = "CIDR range for the Private Service Connect NAT subnet"
  type        = string
  default     = "10.12.0.0/24"
}

variable "allow_global_access" {
  description = "Allow clients from any region in the VPC to reach the Internal ALB"
  type        = bool
  default     = false
}

# ------------------------------------------------------------------------------
# Private CA Service (CAS)
# ------------------------------------------------------------------------------

variable "create_ca_pool" {
  description = "Set to true to create a new CAS CA pool and self-signed root CA; false to reuse existing_ca_pool_id"
  type        = bool
  default     = true
}

variable "existing_ca_pool_id" {
  description = "Full resource ID of an existing CAS CA pool (used when create_ca_pool = false)"
  type        = string
  default     = ""
}

variable "ca_pool_tier" {
  description = "CAS CA pool tier (ENTERPRISE or DEVOPS)"
  type        = string
  default     = "ENTERPRISE"
  validation {
    condition     = contains(["ENTERPRISE", "DEVOPS"], var.ca_pool_tier)
    error_message = "ca_pool_tier must be either ENTERPRISE or DEVOPS."
  }
}

variable "ca_organization" {
  description = "Organization name embedded in the self-signed root CA subject"
  type        = string
  default     = "Internal"
}

variable "ca_deletion_protection" {
  description = "Enable deletion protection on the CAS root CA"
  type        = bool
  default     = true
}

# ------------------------------------------------------------------------------
# Backend Service & Health Check
# ------------------------------------------------------------------------------

variable "backend_group" {
  description = "Optional self-link of an Instance Group or regional NEG to attach to the ILB backend service"
  type        = string
  default     = ""
}

variable "backend_protocol" {
  description = "Protocol used by the backend service (HTTP or HTTPS)"
  type        = string
  default     = "HTTP"
  validation {
    condition     = contains(["HTTP", "HTTPS"], var.backend_protocol)
    error_message = "backend_protocol must be either HTTP or HTTPS."
  }
}

variable "backend_port" {
  description = "Backend port allowed through the ILB proxy firewall rule"
  type        = number
  default     = 8080
}

variable "backend_port_name" {
  description = "Named port used on the backend Instance Group (ignored for NEGs)"
  type        = string
  default     = "http"
}

variable "health_check_port" {
  description = "Port for the HTTP health check"
  type        = number
  default     = 80
}

variable "health_check_path" {
  description = "Request path for the HTTP health check"
  type        = string
  default     = "/"
}

# ------------------------------------------------------------------------------
# Private Service Connect (PSC) Service Attachment
# ------------------------------------------------------------------------------

variable "psc_connection_preference" {
  description = "PSC connection preference (ACCEPT_AUTOMATIC or ACCEPT_MANUAL)"
  type        = string
  default     = "ACCEPT_AUTOMATIC"
  validation {
    condition     = contains(["ACCEPT_AUTOMATIC", "ACCEPT_MANUAL"], var.psc_connection_preference)
    error_message = "psc_connection_preference must be either ACCEPT_AUTOMATIC or ACCEPT_MANUAL."
  }
}

variable "psc_domain_names" {
  description = "Optional DNS domain names to register with the PSC service attachment (trailing dot optional)"
  type        = list(string)
  default     = []
}

variable "psc_consumer_accept_lists" {
  description = "Projects allowed to connect when psc_connection_preference = ACCEPT_MANUAL"
  type = list(object({
    project_id_or_num = string
    connection_limit  = number
  }))
  default = []
}
