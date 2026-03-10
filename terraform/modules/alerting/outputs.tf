output "gcp_alert_policy_names" {
  description = "List of GCP Cloud Monitoring alerting policy display names."
  value = [
    google_monitoring_alert_policy.gke_cpu_high.display_name,
    google_monitoring_alert_policy.gke_memory_high.display_name,
    google_monitoring_alert_policy.gke_oom_kill.display_name,
  ]
}

output "slack_notification_channel_name" {
  description = "GCP notification channel resource name for Slack."
  value       = google_monitoring_notification_channel.slack.name
}
