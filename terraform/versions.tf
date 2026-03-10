# Terraform — GCP SRE Platform

terraform {
  required_version = ">= 1.7.0"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 5.20"
    }
    google-beta = {
      source  = "hashicorp/google-beta"
      version = "~> 5.20"
    }
    datadog = {
      source  = "DataDog/datadog"
      version = "~> 3.37"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 2.27"
    }
  }

  # Remote state — use GCS bucket or Terraform Cloud
  backend "gcs" {
    # bucket = set via -backend-config or TF_VAR equivalent
    prefix = "terraform/sre-platform"
  }
}

provider "google" {
  project = var.project_id
  region  = var.region
}

provider "google-beta" {
  project = var.project_id
  region  = var.region
}

provider "datadog" {
  # api_key and app_key sourced from DATADOG_API_KEY + DATADOG_APP_KEY env vars
  # Never hardcode keys in provider config
  validate_on_plan = true
}

provider "kubernetes" {
  host                   = "https://${module.gke_cluster.cluster_endpoint}"
  token                  = data.google_client_config.current.access_token
  cluster_ca_certificate = base64decode(module.gke_cluster.cluster_ca_certificate)
}

data "google_client_config" "current" {}
