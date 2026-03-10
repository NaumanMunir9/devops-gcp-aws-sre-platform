variable "project_id" {
  description = "GCP project ID."
  type        = string
}

variable "region" {
  description = "GCP region."
  type        = string
}

variable "cluster_name" {
  description = "GKE cluster name."
  type        = string
}

variable "environment" {
  description = "Deployment environment."
  type        = string
}

variable "network_name" {
  description = "VPC network name."
  type        = string
}

variable "subnet_name" {
  description = "Subnetwork name."
  type        = string
}

variable "pods_range_name" {
  description = "Secondary IP range name for pods."
  type        = string
}

variable "services_range_name" {
  description = "Secondary IP range name for services."
  type        = string
}

variable "master_cidr" {
  description = "CIDR block for the GKE control plane."
  type        = string
}

variable "kubernetes_version" {
  description = "GKE Kubernetes version."
  type        = string
}

variable "system_pool_machine_type" {
  description = "Machine type for system node pool."
  type        = string
}

variable "app_pool_machine_type" {
  description = "Machine type for application node pool."
  type        = string
}

variable "app_pool_min_count" {
  description = "Min nodes in application pool."
  type        = number
}

variable "app_pool_max_count" {
  description = "Max nodes in application pool."
  type        = number
}

variable "obs_pool_machine_type" {
  description = "Machine type for observability node pool."
  type        = string
}

variable "datadog_api_key_secret" {
  description = "Secret Manager secret name for Datadog API key."
  type        = string
}

variable "datadog_app_key_secret" {
  description = "Secret Manager secret name for Datadog APP key."
  type        = string
}

variable "common_labels" {
  description = "Labels applied to all resources."
  type        = map(string)
}
