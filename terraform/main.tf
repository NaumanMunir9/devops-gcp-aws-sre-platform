# ---------------------------------------------------------------------------
# Networking — VPC and subnets for GKE private cluster
# ---------------------------------------------------------------------------

resource "google_compute_network" "sre_vpc" {
  name                    = var.network_name
  auto_create_subnetworks = false
  project                 = var.project_id
}

resource "google_compute_subnetwork" "sre_subnet" {
  name          = var.subnet_name
  ip_cidr_range = var.subnet_cidr
  region        = var.region
  network       = google_compute_network.sre_vpc.id
  project       = var.project_id

  # Secondary ranges required by GKE for pods and services
  secondary_ip_range {
    range_name    = "pods"
    ip_cidr_range = var.pods_cidr
  }
  secondary_ip_range {
    range_name    = "services"
    ip_cidr_range = var.services_cidr
  }

  private_ip_google_access = true

  log_config {
    aggregation_interval = "INTERVAL_5_SEC"
    flow_sampling        = 0.5
    metadata             = "INCLUDE_ALL_METADATA"
  }
}

# Cloud NAT — outbound internet for private nodes (image pulls, Datadog intake)
resource "google_compute_router" "sre_router" {
  name    = "${var.cluster_name}-router"
  region  = var.region
  network = google_compute_network.sre_vpc.id
  project = var.project_id
}

resource "google_compute_router_nat" "sre_nat" {
  name                               = "${var.cluster_name}-nat"
  router                             = google_compute_router.sre_router.name
  region                             = var.region
  project                            = var.project_id
  nat_ip_allocate_option             = "AUTO_ONLY"
  source_subnetwork_ip_ranges_to_nat = "ALL_SUBNETWORKS_ALL_IP_RANGES"

  log_config {
    enable = true
    filter = "ERRORS_ONLY"
  }
}

# ---------------------------------------------------------------------------
# GKE Cluster (private, regional, workload identity)
# ---------------------------------------------------------------------------

module "gke_cluster" {
  source = "./modules/gke-cluster"

  project_id         = var.project_id
  region             = var.region
  cluster_name       = var.cluster_name
  environment        = var.environment
  network_name       = google_compute_network.sre_vpc.name
  subnet_name        = google_compute_subnetwork.sre_subnet.name
  pods_range_name    = "pods"
  services_range_name = "services"
  master_cidr        = var.master_cidr
  kubernetes_version = var.kubernetes_version
  common_labels      = var.common_labels

  system_pool_machine_type = var.system_pool_machine_type
  app_pool_machine_type    = var.app_pool_machine_type
  app_pool_min_count       = var.app_pool_min_count
  app_pool_max_count       = var.app_pool_max_count
  obs_pool_machine_type    = var.obs_pool_machine_type

  datadog_api_key_secret = var.datadog_api_key_secret
  datadog_app_key_secret = var.datadog_app_key_secret
}

# ---------------------------------------------------------------------------
# Datadog Monitoring — SLOs, burn-rate monitors, dashboards
# ---------------------------------------------------------------------------

module "datadog_monitoring" {
  source = "./modules/datadog-monitoring"

  environment         = var.environment
  cluster_name        = var.cluster_name
  slo_target          = var.slo_target
  alert_slack_channel = var.alert_slack_channel
  jira_project_key    = var.jira_project_key

  depends_on = [module.gke_cluster]
}

# ---------------------------------------------------------------------------
# Alerting — GCP Cloud Monitoring native alerts + Datadog infra monitors
# ---------------------------------------------------------------------------

module "alerting" {
  source = "./modules/alerting"

  project_id          = var.project_id
  environment         = var.environment
  cluster_name        = var.cluster_name
  alert_slack_channel = var.alert_slack_channel
  common_labels       = var.common_labels

  datadog_cluster_monitor_ids = module.datadog_monitoring.monitor_ids

  depends_on = [module.gke_cluster, module.datadog_monitoring]
}
