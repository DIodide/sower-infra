output "service_url" {
  description = "Deterministic URL of the sower-api Cloud Run service."
  value       = local.service_url
}

output "artifact_repo" {
  description = "Docker repository path to push images to."
  value       = "${var.region}-docker.pkg.dev/${var.project_id}/${google_artifact_registry_repository.sower.repository_id}"
}

output "queue_name" {
  description = "Cloud Tasks queue name."
  value       = google_cloud_tasks_queue.apply_queue.name
}

output "deployer_sa_email" {
  description = "Service account email for GitHub Actions to impersonate."
  value       = google_service_account.github_deployer.email
}

output "wif_provider_name" {
  description = "Full WIF provider resource name for google-github-actions/auth (workload_identity_provider input)."
  value       = google_iam_workload_identity_pool_provider.github_oidc.name
}

output "ingest_api_key" {
  description = "Generated INGEST_API_KEY (also stored in Secret Manager as ingest-api-key)."
  value       = random_password.ingest_api_key.result
  sensitive   = true
}

output "sql_connection_name" {
  description = "Cloud SQL connection name (project:region:instance) for cloud-sql-proxy / socket mounts."
  value       = google_sql_database_instance.sower_pg.connection_name
}

output "vault_bucket" {
  description = "GCS bucket for the document vault (VAULT_BUCKET env of api + dashboard)."
  value       = google_storage_bucket.vault.name
}

output "database_url" {
  description = "App connection string (unix-socket form). For local use, run cloud-sql-proxy and swap host."
  value       = local.database_url
  sensitive   = true
}
