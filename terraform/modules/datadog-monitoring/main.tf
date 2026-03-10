# ---------------------------------------------------------------------------
# Datadog SLO — API Availability (metric-based)
# ---------------------------------------------------------------------------

resource "datadog_service_level_objective" "api_availability" {
  name        = "[${var.environment}] API Availability — ${var.cluster_name}"
  type        = "metric"
  description = "Tracks the percentage of successful API requests (non-5xx) over 30 days."

  query {
    numerator   = "sum:trace.web.request.hits{env:${var.environment},http.status_code:!5*}.as_count()"
    denominator = "sum:trace.web.request.hits{env:${var.environment}}.as_count()"
  }

  thresholds {
    timeframe       = "30d"
    target          = var.slo_target
    warning         = var.slo_target - 0.1
    target_display  = tostring(var.slo_target)
    warning_display = tostring(var.slo_target - 0.1)
  }

  tags = [
    "env:${var.environment}",
    "cluster:${var.cluster_name}",
    "managed-by:terraform",
    "team:sre",
  ]
}

# ---------------------------------------------------------------------------
# Datadog SLO — API Latency P99 (monitor-based)
# ---------------------------------------------------------------------------

resource "datadog_monitor" "api_latency_p99" {
  name    = "[${var.environment}] API P99 Latency > 500ms — ${var.cluster_name}"
  type    = "metric alert"
  message = <<-EOT
    P99 API latency exceeded 500ms on ${var.cluster_name} (${var.environment}).

    **Action:** Check APM traces for slow endpoints.
    Runbook: https://github.com/NaumanMunir9/devops-gcp-aws-sre-platform/blob/main/runbooks/incident-response-p2.md

    @slack-${trimprefix(var.alert_slack_channel, "#")}
  EOT

  query = "avg(last_5m):p99:trace.web.request{env:${var.environment}} > 0.5"

  monitor_thresholds {
    critical          = 0.5
    warning           = 0.35
    critical_recovery = 0.45
    warning_recovery  = 0.3
  }

  notify_no_data    = false
  renotify_interval = 60
  require_full_window = false

  tags = [
    "env:${var.environment}",
    "cluster:${var.cluster_name}",
    "managed-by:terraform",
    "team:sre",
    "slo:latency",
  ]
}

# ---------------------------------------------------------------------------
# Datadog Monitor — Fast Burn Rate Alert (P1)
# Error budget burn rate > 14× over 1h → pages on-call immediately
# ---------------------------------------------------------------------------

resource "datadog_monitor" "slo_fast_burn" {
  name    = "[${var.environment}] SLO Fast Burn (>14×) — ${var.cluster_name} P1"
  type    = "slo alert"
  message = <<-EOT
    CRITICAL: Error budget burning at >14× rate over the last 1 hour.
    At this rate, the monthly error budget will be exhausted in under 2 hours.

    Cluster: ${var.cluster_name}
    Environment: ${var.environment}
    SLO Target: ${var.slo_target}%

    **Immediate Action Required — P1 Response (≤15 min)**
    Runbook: https://github.com/NaumanMunir9/devops-gcp-aws-sre-platform/blob/main/runbooks/incident-response-p1.md

    @pagerduty-sre-oncall @slack-${trimprefix(var.alert_slack_channel, "#")}
  EOT

  slo_id         = datadog_service_level_objective.api_availability.id
  error_budget_remaining = 2
  timeframe      = "7d"
  burn_rate_alert_thresholds {
    critical = 14.4
    warning  = 7.2
    critical_short_window = "1h"
    warning_short_window  = "1h"
    critical_long_window  = "5h"
    warning_long_window   = "5h"
  }

  tags = [
    "env:${var.environment}",
    "cluster:${var.cluster_name}",
    "managed-by:terraform",
    "team:sre",
    "severity:p1",
  ]
}

# ---------------------------------------------------------------------------
# Datadog Monitor — Slow Burn Rate Alert (P2)
# Error budget burn rate > 6× over 6h → Slack alert + JIRA ticket
# ---------------------------------------------------------------------------

resource "datadog_monitor" "slo_slow_burn" {
  name    = "[${var.environment}] SLO Slow Burn (>6×) — ${var.cluster_name} P2"
  type    = "slo alert"
  message = <<-EOT
    WARNING: Error budget burning at >6× rate over the last 6 hours.
    Projected to exhaust monthly budget within ~5 days if not addressed.

    Cluster: ${var.cluster_name}
    Environment: ${var.environment}

    **P2 Response — Review and triage within 30 minutes.**
    Runbook: https://github.com/NaumanMunir9/devops-gcp-aws-sre-platform/blob/main/runbooks/incident-response-p2.md

    @slack-${trimprefix(var.alert_slack_channel, "#")}
  EOT

  slo_id         = datadog_service_level_objective.api_availability.id
  error_budget_remaining = 10
  timeframe      = "7d"
  burn_rate_alert_thresholds {
    critical = 6
    warning  = 3
    critical_short_window = "6h"
    warning_short_window  = "6h"
    critical_long_window  = "1d"
    warning_long_window   = "1d"
  }

  tags = [
    "env:${var.environment}",
    "cluster:${var.cluster_name}",
    "managed-by:terraform",
    "team:sre",
    "severity:p2",
  ]
}

# ---------------------------------------------------------------------------
# Datadog Monitor — GKE Node Not Ready
# ---------------------------------------------------------------------------

resource "datadog_monitor" "gke_node_not_ready" {
  name    = "[${var.environment}] GKE Node NotReady — ${var.cluster_name}"
  type    = "metric alert"
  message = <<-EOT
    One or more GKE nodes in cluster ${var.cluster_name} are in NotReady state.
    Pods may be evicted or pending scheduling.

    Runbook: https://github.com/NaumanMunir9/devops-gcp-aws-sre-platform/blob/main/runbooks/gke-troubleshooting.md#node-not-ready

    @slack-${trimprefix(var.alert_slack_channel, "#")}
  EOT

  query = "max(last_5m):sum:kubernetes_state.node.by_condition{cluster_name:${var.cluster_name},condition:ready,status:false} >= 1"

  monitor_thresholds {
    critical = 1
    warning  = 1
  }

  notify_no_data    = false
  renotify_interval = 30
  require_full_window = false

  tags = [
    "env:${var.environment}",
    "cluster:${var.cluster_name}",
    "managed-by:terraform",
    "team:sre",
  ]
}

# ---------------------------------------------------------------------------
# Datadog Monitor — Pod CrashLoopBackOff
# ---------------------------------------------------------------------------

resource "datadog_monitor" "pod_crashloop" {
  name    = "[${var.environment}] Pod CrashLoopBackOff — ${var.cluster_name}"
  type    = "metric alert"
  message = <<-EOT
    Pod(s) in CrashLoopBackOff in cluster ${var.cluster_name}.

    **Immediate investigation required.**
    ```
    kubectl get pods -A | grep -v Running | grep -v Completed
    kubectl describe pod <pod-name> -n <namespace>
    kubectl logs <pod-name> -n <namespace> --previous
    ```
    Runbook: https://github.com/NaumanMunir9/devops-gcp-aws-sre-platform/blob/main/runbooks/kubernetes-debugging.md#crashloopbackoff

    @slack-${trimprefix(var.alert_slack_channel, "#")}
  EOT

  query = "max(last_5m):sum:kubernetes_state.container.restarts{cluster_name:${var.cluster_name}} by {pod_name,namespace} > 5"

  monitor_thresholds {
    critical = 5
    warning  = 3
  }

  notify_no_data    = false
  renotify_interval = 15
  require_full_window = false

  tags = [
    "env:${var.environment}",
    "cluster:${var.cluster_name}",
    "managed-by:terraform",
    "team:sre",
  ]
}

# ---------------------------------------------------------------------------
# Datadog Dashboard — GKE SRE Overview
# ---------------------------------------------------------------------------

resource "datadog_dashboard" "gke_sre_overview" {
  title        = "GKE SRE Overview — ${var.cluster_name} (${var.environment})"
  description  = "Managed by Terraform. Key SRE signals: availability SLO, error budget, node health, pod status, latency."
  layout_type  = "ordered"
  is_read_only = false

  widget {
    alert_graph_definition {
      alert_id  = datadog_monitor.slo_fast_burn.id
      viz_type  = "timeseries"
      title     = "SLO Fast Burn Rate (P1)"
      live_span = "1h"
    }
  }

  widget {
    alert_graph_definition {
      alert_id  = datadog_monitor.api_latency_p99.id
      viz_type  = "timeseries"
      title     = "API P99 Latency"
      live_span = "4h"
    }
  }

  widget {
    alert_graph_definition {
      alert_id  = datadog_monitor.gke_node_not_ready.id
      viz_type  = "toplist"
      title     = "Node NotReady Count"
      live_span = "1h"
    }
  }

  tags = [
    "env:${var.environment}",
    "cluster:${var.cluster_name}",
    "managed-by:terraform",
  ]
}
