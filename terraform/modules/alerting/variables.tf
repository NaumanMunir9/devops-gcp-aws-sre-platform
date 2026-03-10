variable "project_id" {
  description = "GCP project ID."
  type        = string
}

variable "environment" {
  description = "Deployment environment."
  type        = string
}

variable "cluster_name" {
  description = "GKE cluster name."
  type        = string
}

variable "alert_slack_channel" {
  description = "Slack channel for alerts."
  type        = string
}

variable "common_labels" {
  description = "Labels applied to all resources."
  type        = map(string)
}

variable "datadog_cluster_monitor_ids" {
  description = "Monitor IDs from the datadog-monitoring module."
  type        = map(string)
}
