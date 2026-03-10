# ---------------------------------------------------------------------------
# GKE Private Cluster
# ---------------------------------------------------------------------------

resource "google_container_cluster" "primary" {
  provider = google-beta
  name     = var.cluster_name
  location = var.region   # regional cluster — HA across 3 zones
  project  = var.project_id

  # Remove default node pool immediately; managed pools defined below
  remove_default_node_pool = true
  initial_node_count       = 1

  network    = var.network_name
  subnetwork = var.subnet_name

  # Private cluster — nodes and control plane have no public IPs
  private_cluster_config {
    enable_private_nodes    = true
    enable_private_endpoint = false    # keep public endpoint accessible for CD pipelines
    master_ipv4_cidr_block  = var.master_cidr
  }

  ip_allocation_policy {
    cluster_secondary_range_name  = var.pods_range_name
    services_secondary_range_name = var.services_range_name
  }

  # Workload Identity — replaces node-level service account key files
  workload_identity_config {
    workload_pool = "${var.project_id}.svc.id.goog"
  }

  # Binary Authorization — only signed container images from Artifact Registry
  binary_authorization {
    evaluation_mode = "PROJECT_SINGLETON_POLICY_ENFORCE"
  }

  # Enable GKE Dataplane V2 (eBPF-based networking, required for NetworkPolicy)
  datapath_provider = "ADVANCED_DATAPATH"

  network_policy {
    enabled  = true
    provider = "CALICO"
  }

  # Shielded GKE nodes — secure boot + integrity monitoring
  enable_shielded_nodes = true

  # Autopilot-style maintenance window — Sunday 04:00–06:00 UTC
  maintenance_policy {
    recurring_window {
      start_time = "2024-01-07T04:00:00Z"
      end_time   = "2024-01-07T06:00:00Z"
      recurrence = "FREQ=WEEKLY;BYDAY=SU"
    }
  }

  # Cluster add-ons
  addons_config {
    http_load_balancing {
      disabled = false
    }
    horizontal_pod_autoscaling {
      disabled = false
    }
    gce_persistent_disk_csi_driver_config {
      enabled = true
    }
    gcs_fuse_csi_driver_config {
      enabled = true
    }
  }

  # Logging and monitoring — send to Cloud Logging + Cloud Monitoring
  logging_config {
    enable_components = ["SYSTEM_COMPONENTS", "WORKLOADS", "APISERVER", "CONTROLLER_MANAGER", "SCHEDULER"]
  }

  monitoring_config {
    enable_components = ["SYSTEM_COMPONENTS", "APISERVER", "CONTROLLER_MANAGER", "SCHEDULER", "STORAGE", "POD", "DAEMONSET", "DEPLOYMENT", "STATEFULSET", "HPA", "CADVISOR", "KUBELET"]

    managed_prometheus {
      enabled = true
    }
  }

  release_channel {
    channel = "REGULAR"
  }

  resource_labels = merge(var.common_labels, {
    environment = var.environment
    cluster     = var.cluster_name
  })
}

# ---------------------------------------------------------------------------
# System Node Pool — kube-system workloads
# ---------------------------------------------------------------------------

resource "google_container_node_pool" "system" {
  name     = "system-pool"
  cluster  = google_container_cluster.primary.name
  location = var.region
  project  = var.project_id

  initial_node_count = 1

  autoscaling {
    min_node_count = 1
    max_node_count = 3
  }

  management {
    auto_repair  = true
    auto_upgrade = true
  }

  node_config {
    machine_type = var.system_pool_machine_type
    disk_type    = "pd-ssd"
    disk_size_gb = 100

    service_account = google_service_account.gke_node_sa.email
    oauth_scopes = [
      "https://www.googleapis.com/auth/cloud-platform",
    ]

    workload_metadata_config {
      mode = "GKE_METADATA"
    }

    shielded_instance_config {
      enable_secure_boot          = true
      enable_integrity_monitoring = true
    }

    labels = merge(var.common_labels, {
      pool        = "system"
      environment = var.environment
    })
  }
}

# ---------------------------------------------------------------------------
# Application Node Pool — production workloads
# ---------------------------------------------------------------------------

resource "google_container_node_pool" "application" {
  name     = "app-pool"
  cluster  = google_container_cluster.primary.name
  location = var.region
  project  = var.project_id

  initial_node_count = 1

  autoscaling {
    min_node_count = var.app_pool_min_count
    max_node_count = var.app_pool_max_count
  }

  management {
    auto_repair  = true
    auto_upgrade = true
  }

  node_config {
    machine_type = var.app_pool_machine_type
    disk_type    = "pd-ssd"
    disk_size_gb = 100

    service_account = google_service_account.gke_node_sa.email
    oauth_scopes = [
      "https://www.googleapis.com/auth/cloud-platform",
    ]

    workload_metadata_config {
      mode = "GKE_METADATA"
    }

    shielded_instance_config {
      enable_secure_boot          = true
      enable_integrity_monitoring = true
    }

    labels = merge(var.common_labels, {
      pool        = "application"
      environment = var.environment
    })
  }
}

# ---------------------------------------------------------------------------
# Observability Node Pool — Datadog DaemonSet (tainted to isolate)
# ---------------------------------------------------------------------------

resource "google_container_node_pool" "observability" {
  name     = "observability-pool"
  cluster  = google_container_cluster.primary.name
  location = var.region
  project  = var.project_id

  initial_node_count = 1

  autoscaling {
    min_node_count = 1
    max_node_count = 3
  }

  management {
    auto_repair  = true
    auto_upgrade = true
  }

  node_config {
    machine_type = var.obs_pool_machine_type
    disk_type    = "pd-standard"
    disk_size_gb = 50

    service_account = google_service_account.gke_node_sa.email
    oauth_scopes = [
      "https://www.googleapis.com/auth/cloud-platform",
    ]

    taint {
      key    = "observability"
      value  = "true"
      effect = "NO_SCHEDULE"
    }

    workload_metadata_config {
      mode = "GKE_METADATA"
    }

    shielded_instance_config {
      enable_secure_boot          = true
      enable_integrity_monitoring = true
    }

    labels = merge(var.common_labels, {
      pool        = "observability"
      environment = var.environment
    })
  }
}

# ---------------------------------------------------------------------------
# Service Accounts — node SA + Workload Identity SA
# ---------------------------------------------------------------------------

# Node service account — minimal permissions (nodes pull images and write logs only)
resource "google_service_account" "gke_node_sa" {
  account_id   = "${var.cluster_name}-node-sa"
  display_name = "GKE Node Service Account — ${var.cluster_name}"
  project      = var.project_id
}

resource "google_project_iam_member" "node_sa_log_writer" {
  project = var.project_id
  role    = "roles/logging.logWriter"
  member  = "serviceAccount:${google_service_account.gke_node_sa.email}"
}

resource "google_project_iam_member" "node_sa_metric_writer" {
  project = var.project_id
  role    = "roles/monitoring.metricWriter"
  member  = "serviceAccount:${google_service_account.gke_node_sa.email}"
}

resource "google_project_iam_member" "node_sa_monitoring_viewer" {
  project = var.project_id
  role    = "roles/monitoring.viewer"
  member  = "serviceAccount:${google_service_account.gke_node_sa.email}"
}

# Workload Identity SA — bound to the datadog Kubernetes service account
resource "google_service_account" "workload_identity_sa" {
  account_id   = "${var.cluster_name}-wi-sa"
  display_name = "Workload Identity SA — ${var.cluster_name}"
  project      = var.project_id
}

# Allow the Datadog KSA to impersonate this GSA
resource "google_service_account_iam_binding" "workload_identity_binding" {
  service_account_id = google_service_account.workload_identity_sa.name
  role               = "roles/iam.workloadIdentityUser"

  members = [
    "serviceAccount:${var.project_id}.svc.id.goog[datadog/datadog-agent]",
  ]
}

# Grant the GSA access to read Datadog secrets from Secret Manager
resource "google_secret_manager_secret_iam_member" "datadog_api_key_access" {
  project   = var.project_id
  secret_id = var.datadog_api_key_secret
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${google_service_account.workload_identity_sa.email}"
}

resource "google_secret_manager_secret_iam_member" "datadog_app_key_access" {
  project   = var.project_id
  secret_id = var.datadog_app_key_secret
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${google_service_account.workload_identity_sa.email}"
}
