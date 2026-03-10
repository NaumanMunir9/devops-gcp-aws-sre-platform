# ---------------------------------------------------------------------------
# GCP Cloud Monitoring Alerting — native GCP alerts alongside Datadog
# ---------------------------------------------------------------------------

# Notification channel — Slack via GCP pubsub/webhook bridge
resource "google_monitoring_notification_channel" "slack" {
  project      = var.project_id
  display_name = "Slack ${var.alert_slack_channel}"
  type         = "slack"

  labels = {
    channel_name = var.alert_slack_channel
  }

  # auth_token set via google_monitoring_notification_channel_secret_version
  # (not shown here — configure via GCP Console or separate tf apply)
}

# ---------------------------------------------------------------------------
# Alert: GKE system node CPU > 85% for 5 min
# ---------------------------------------------------------------------------

resource "google_monitoring_alert_policy" "gke_cpu_high" {
  project      = var.project_id
  display_name = "[${var.environment}] GKE Node CPU > 85% — ${var.cluster_name}"
  combiner     = "OR"
  enabled      = true

  conditions {
    display_name = "GKE Node CPU utilization > 85%"

    condition_threshold {
      filter          = "resource.type = \"k8s_node\" AND resource.labels.cluster_name = \"${var.cluster_name}\" AND metric.type = \"kubernetes.io/node/cpu/allocatable_utilization\""
      duration        = "300s"
      comparison      = "COMPARISON_GT"
      threshold_value = 0.85

      aggregations {
        alignment_period   = "60s"
        per_series_aligner = "ALIGN_MEAN"
      }
    }
  }

  notification_channels = [google_monitoring_notification_channel.slack.name]

  alert_strategy {
    auto_close = "1800s"  # auto-close after 30 min if resolved
  }

  user_labels = merge(var.common_labels, {
    environment = var.environment
    severity    = "warning"
  })
}

# ---------------------------------------------------------------------------
# Alert: GKE node memory > 90%
# ---------------------------------------------------------------------------

resource "google_monitoring_alert_policy" "gke_memory_high" {
  project      = var.project_id
  display_name = "[${var.environment}] GKE Node Memory > 90% — ${var.cluster_name}"
  combiner     = "OR"
  enabled      = true

  conditions {
    display_name = "GKE Node memory utilization > 90%"

    condition_threshold {
      filter          = "resource.type = \"k8s_node\" AND resource.labels.cluster_name = \"${var.cluster_name}\" AND metric.type = \"kubernetes.io/node/memory/allocatable_utilization\""
      duration        = "300s"
      comparison      = "COMPARISON_GT"
      threshold_value = 0.90

      aggregations {
        alignment_period   = "60s"
        per_series_aligner = "ALIGN_MEAN"
      }
    }
  }

  notification_channels = [google_monitoring_notification_channel.slack.name]

  alert_strategy {
    auto_close = "1800s"
  }

  user_labels = merge(var.common_labels, {
    environment = var.environment
    severity    = "warning"
  })
}

# ---------------------------------------------------------------------------
# Alert: GKE container OOMKill
# ---------------------------------------------------------------------------

resource "google_monitoring_alert_policy" "gke_oom_kill" {
  project      = var.project_id
  display_name = "[${var.environment}] GKE Container OOMKill — ${var.cluster_name}"
  combiner     = "OR"
  enabled      = true

  conditions {
    display_name = "Container OOMKill count > 0"

    condition_threshold {
      filter          = "resource.type = \"k8s_container\" AND resource.labels.cluster_name = \"${var.cluster_name}\" AND metric.type = \"kubernetes.io/container/memory/oom_count\""
      duration        = "0s"   # alert on first occurrence
      comparison      = "COMPARISON_GT"
      threshold_value = 0

      aggregations {
        alignment_period   = "60s"
        per_series_aligner = "ALIGN_RATE"
      }
    }
  }

  notification_channels = [google_monitoring_notification_channel.slack.name]

  alert_strategy {
    auto_close = "600s"
  }

  user_labels = merge(var.common_labels, {
    environment = var.environment
    severity    = "critical"
  })
}

# ---------------------------------------------------------------------------
# Alert: GKE cluster uptime check (via GCP Uptime Monitoring)
# ---------------------------------------------------------------------------

resource "google_monitoring_uptime_check_config" "gke_api_endpoint" {
  project      = var.project_id
  display_name = "GKE API Health — ${var.cluster_name} (${var.environment})"
  timeout      = "10s"
  period       = "60s"

  http_check {
    path         = "/healthz"
    port         = 443
    use_ssl      = true
    validate_ssl = true
  }

  monitored_resource {
    type = "uptime_url"
    labels = {
      project_id = var.project_id
      host       = "gke-api.${var.cluster_name}.internal"  # replace with actual endpoint
    }
  }
}
