output "cluster_name" {
  description = "GKE cluster name."
  value       = google_container_cluster.primary.name
}

output "cluster_endpoint" {
  description = "GKE cluster private endpoint IP."
  value       = google_container_cluster.primary.private_cluster_config[0].private_endpoint
  sensitive   = true
}

output "cluster_ca_certificate" {
  description = "Base64-encoded cluster CA certificate."
  value       = google_container_cluster.primary.master_auth[0].cluster_ca_certificate
  sensitive   = true
}

output "workload_identity_service_account_email" {
  description = "Email of the Workload Identity GSA."
  value       = google_service_account.workload_identity_sa.email
}

output "node_service_account_email" {
  description = "Email of the GKE node SA."
  value       = google_service_account.gke_node_sa.email
}
