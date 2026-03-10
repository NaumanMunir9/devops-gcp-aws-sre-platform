output "cluster_name" {
  description = "Name of the provisioned GKE cluster."
  value       = module.gke_cluster.cluster_name
}

output "cluster_region" {
  description = "Region of the GKE cluster (used in gcloud get-credentials)."
  value       = var.region
}

output "cluster_endpoint" {
  description = "Private endpoint IP of the GKE control plane."
  value       = module.gke_cluster.cluster_endpoint
  sensitive   = true
}

output "cluster_ca_certificate" {
  description = "Base64-encoded CA certificate for the GKE cluster."
  value       = module.gke_cluster.cluster_ca_certificate
  sensitive   = true
}

output "workload_identity_service_account" {
  description = "GCP service account email used for Workload Identity."
  value       = module.gke_cluster.workload_identity_service_account_email
}

output "datadog_monitor_ids" {
  description = "Map of monitor name → Datadog monitor ID."
  value       = module.datadog_monitoring.monitor_ids
}

output "datadog_slo_ids" {
  description = "Map of SLO name → Datadog SLO ID."
  value       = module.datadog_monitoring.slo_ids
}

output "gcp_alert_policy_names" {
  description = "List of GCP Cloud Monitoring alerting policy names created."
  value       = module.alerting.gcp_alert_policy_names
}

output "kubectl_get_credentials_command" {
  description = "Command to configure kubectl for this cluster."
  value       = "gcloud container clusters get-credentials ${module.gke_cluster.cluster_name} --region ${var.region} --project ${var.project_id}"
}
