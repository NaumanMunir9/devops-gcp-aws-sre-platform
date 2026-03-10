output "monitor_ids" {
  description = "Map of monitor name → Datadog monitor ID."
  value = {
    api_latency_p99     = datadog_monitor.api_latency_p99.id
    slo_fast_burn       = datadog_monitor.slo_fast_burn.id
    slo_slow_burn       = datadog_monitor.slo_slow_burn.id
    gke_node_not_ready  = datadog_monitor.gke_node_not_ready.id
    pod_crashloop       = datadog_monitor.pod_crashloop.id
  }
}

output "slo_ids" {
  description = "Map of SLO name → Datadog SLO ID."
  value = {
    api_availability = datadog_service_level_objective.api_availability.id
  }
}

output "dashboard_url" {
  description = "URL of the GKE SRE overview dashboard."
  value       = datadog_dashboard.gke_sre_overview.url
}
