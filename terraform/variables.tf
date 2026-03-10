variable "project_id" {
  description = "GCP project ID where the SRE platform will be deployed."
  type        = string
}

variable "region" {
  description = "GCP region for GKE cluster and regional resources."
  type        = string
  default     = "us-central1"
}

variable "environment" {
  description = "Deployment environment. Used for resource naming and tagging."
  type        = string
  default     = "production"

  validation {
    condition     = contains(["production", "staging"], var.environment)
    error_message = "environment must be 'production' or 'staging'."
  }
}

variable "cluster_name" {
  description = "Name of the GKE cluster."
  type        = string
  default     = "sre-platform"
}

variable "network_name" {
  description = "Name of the VPC network for the GKE cluster."
  type        = string
  default     = "sre-vpc"
}

variable "subnet_name" {
  description = "Name of the subnetwork for GKE nodes."
  type        = string
  default     = "sre-subnet"
}

variable "subnet_cidr" {
  description = "Primary CIDR block for GKE node subnetwork."
  type        = string
  default     = "10.10.0.0/20"
}

variable "pods_cidr" {
  description = "Secondary CIDR range for Kubernetes pods."
  type        = string
  default     = "10.20.0.0/16"
}

variable "services_cidr" {
  description = "Secondary CIDR range for Kubernetes services."
  type        = string
  default     = "10.30.0.0/20"
}

variable "master_cidr" {
  description = "CIDR block for the GKE control plane private endpoint."
  type        = string
  default     = "172.16.0.0/28"
}

variable "kubernetes_version" {
  description = "GKE Kubernetes version (channel: REGULAR)."
  type        = string
  default     = "1.29"
}

# ---------------------------------------------------------------------------
# Node Pool sizing
# ---------------------------------------------------------------------------

variable "system_pool_machine_type" {
  description = "Machine type for the system node pool."
  type        = string
  default     = "e2-standard-4"
}

variable "app_pool_machine_type" {
  description = "Machine type for the application workload node pool."
  type        = string
  default     = "e2-standard-8"
}

variable "app_pool_min_count" {
  description = "Minimum number of nodes in the application pool (per zone)."
  type        = number
  default     = 1
}

variable "app_pool_max_count" {
  description = "Maximum number of nodes in the application pool (per zone)."
  type        = number
  default     = 10
}

variable "obs_pool_machine_type" {
  description = "Machine type for the observability (Datadog) node pool."
  type        = string
  default     = "e2-standard-4"
}

# ---------------------------------------------------------------------------
# Datadog / Observability
# ---------------------------------------------------------------------------

variable "datadog_api_key_secret" {
  description = "GCP Secret Manager secret name holding the Datadog API key."
  type        = string
  default     = "datadog-api-key"
}

variable "datadog_app_key_secret" {
  description = "GCP Secret Manager secret name holding the Datadog APP key."
  type        = string
  default     = "datadog-app-key"
}

variable "slo_target" {
  description = "SLO availability target as a percentage (e.g. 99.9)."
  type        = number
  default     = 99.9

  validation {
    condition     = var.slo_target > 90 && var.slo_target <= 100
    error_message = "slo_target must be between 90 and 100."
  }
}

variable "alert_slack_channel" {
  description = "Slack channel for P2 SRE alerts (e.g. '#sre-alerts')."
  type        = string
  default     = "#sre-alerts"
}

variable "pagerduty_service_key_secret" {
  description = "GCP Secret Manager secret name holding the PagerDuty service key."
  type        = string
  default     = "pagerduty-service-key"
}

# ---------------------------------------------------------------------------
# JIRA / Ticketing
# ---------------------------------------------------------------------------

variable "jira_project_key" {
  description = "JIRA project key for auto-created incident tickets (e.g. 'SRE')."
  type        = string
  default     = "SRE"
}

# ---------------------------------------------------------------------------
# Tags / Labels
# ---------------------------------------------------------------------------

variable "common_labels" {
  description = "Labels applied to all GCP resources."
  type        = map(string)
  default = {
    managed-by  = "terraform"
    team        = "sre"
    cost-centre = "platform"
  }
}
