variable "environment" {
  description = "Deployment environment."
  type        = string
}

variable "cluster_name" {
  description = "GKE cluster name (used in monitor names and tags)."
  type        = string
}

variable "slo_target" {
  description = "SLO availability target percentage."
  type        = number
}

variable "alert_slack_channel" {
  description = "Slack channel for P2 alerts."
  type        = string
}

variable "jira_project_key" {
  description = "JIRA project key for incident tickets."
  type        = string
}
